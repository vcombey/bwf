// Lives in the checker worker. No project cache survives the development session.
import { createHash } from "node:crypto";
import { readFileSync, readdirSync, writeFileSync, mkdirSync, statSync, existsSync } from "node:fs";
import { dirname, join, relative } from "node:path";

export const profile = process.env.BWF_BENCH_PHASES === "1";
export function phase(label: string, ms: number) {
  if (profile) console.error("BWF-PHASE", label, Math.round(ms * 1000));
}

// Host binaries are content-addressed. Remember only paths returned by
// bend-tool, including its nested resolutions. Recheck the inputs each plan.
const resolved = new Map<string,string>();
let record = "";
export function toolchains(root: string) {
  const bins = join(root,".bwf/toolchains");
  const compilers = readdirSync(bins).map(v => join(bins,v,"bin/bend")).filter(existsSync);
  const external = Bun.which("bend");
  if (external) compilers.push(external);
  return [...compilers,process.execPath,join(root,"scripts/bend-tool")];
}

export function resolveTools(root: string, tmp: string) {
  let identity = "";
  try {
    const sources = ["scripts","libs"].flatMap(dir => files(join(root,dir)))
      .filter(path => /\.(bend|c|ts|js|json)$/.test(path));
    identity = [...sources,...toolchains(root)].sort().map(stamp).join("\n");
  } catch { /* Untrackable input. Discard previous results. */ }
  if (!identity || tools !== identity) {
    tools = identity;
    contracts = pkg = views = lowered = undefined;
    queries.clear();
    resolved.clear();
  }
  record = identity ? join(tmp,"resolved-tools") : "";
  return identity;
}

export function run(root: string, args: string[], env = {}) {
  const log = args[0] === "Assets" ? "" : record;
  if (log) writeFileSync(log,"");
  const result = Bun.spawnSync([join(root, "scripts/bend-tool"), ...args], {
    env: { ...process.env, ...env, BWF_DEV_TOOL_RECORD: log,
      BWF_DEV_TOOLS: log ? [...resolved.values()].join(" ") : "" }, stdout: "pipe", stderr: "pipe", timeout: 1200000,
  });
  if (result.stderr.length) process.stderr.write(result.stderr);
  if (!result.success) throw Error(result.stdout.toString() || args[0] + " failed");
  if (log) {
    for (const name of readFileSync(log,"utf8").split("\n")) {
      const match = /^([A-Za-z]+)-[0-9a-f]{64}$/.exec(name);
      if (match) resolved.set(match[1],name);
    }
  }
  return result.stdout;
}

// Compare the exact manifest produced by SqlSyntax, including imports. The database
// owner replaces its private socket directory whenever a migration changes.
let contracts: { manifest: Buffer, generated: Buffer, forms: Buffer, documents: Map<string,string> } | undefined;
let schema = "";
let queries = new Map<string, Buffer>();
let pkg: { key: string, data: Buffer, manifest: string } | undefined;
let views: { input: Buffer, forms: Buffer, output: Buffer } | undefined;
let tools = "";
type SqlKey = { common: string, files: Map<string,string>, base: string };
type Snapshot = { key: SqlKey, result: Buffer, modules: Map<string,Buffer> };
let lowered: Snapshot | undefined;

export type Row = [string, string, string | null, (string|null)[], Record<string,string>];
const digest = (text: string) => createHash("sha256").update(text).digest("hex");

// Mirror Sources.syntax and Projections.resolve. Only qualified records read
// another file. Keep the resolved aliases, rendered source and local syntax.
function sqlInputs(tmp: string): SqlKey | undefined {
  const {stage, files: rows, ...layout} = JSON.parse(readFileSync(join(tmp,"plan"),"utf8"));
  if (stage !== join(tmp,"source") || !existsSync(join(tmp,"package"))) return;
  const rendered = join(tmp,"rendered");
  const views = existsSync(rendered) ? JSON.parse(readFileSync(rendered,"utf8")) : {};
  const generated = contracts ? JSON.parse(contracts.generated.toString()) : {};
  const common = createHash("sha256").update(JSON.stringify(layout)).update(readFileSync(join(tmp,"package")));
  const providers = new Map<string,string>();
  const files = new Map<string,string>();
  let models = false;
  for (const [path,raw,syntax] of rows as Row[]) {
    const model = path.endsWith(".bend") && (syntax ?? raw).includes("Bwf.Db");
    models ||= model;
    common.update(JSON.stringify([path,model, path.endsWith(".mf2.json") ? raw : null]));
    providers.set(path,digest(views[path] ?? generated[path] ?? syntax ?? raw));
  }
  for (const row of rows as Row[]) {
    const [path,,,records,aliases] = row;
    if (!records.length) continue;
    const deps = records.map(name => {
      if (!name?.includes(".")) return null;
      const provider = aliases[name.split(".")[0]];
      return providers.get(provider);
    });
    files.set(path,digest(JSON.stringify([row,views[path],deps])));
  }
  if (models || files.size) return {common:common.digest("hex"),files,base:layout.base};
}

function restoreSql(tmp: string, key: SqlKey, old: Snapshot) {
  if (key.common !== old.key.common) return false;
  const same = [...key.files.keys()].filter(path => key.files.get(path) === old.key.files.get(path));
  const all = same.length === key.files.size && same.length === old.key.files.size;
  if (!all && !same.length) return false;
  let modules = old.modules;
  if (all) {
    writeFileSync(join(tmp,"lowered"),old.result);
  } else {
    const [sources,positions] = JSON.parse(old.result.toString());
    const kept = new Set<string>();
    modules = new Map();
    for (const path of same) {
      // Same path hash as SqlMetadata.Stage.stage. Never guess on a mismatch.
      const id = "BwfSql_" + digest(path).slice(0,12);
      const file = join(dirname(relative(key.base,path)),id + ".bend");
      const data = old.modules.get(file);
      if (!data || kept.has(id) || typeof sources[path] !== "string") return false;
      kept.add(id);
      modules.set(file,data);
    }
    const sites = Object.entries(positions).filter(([label]) => kept.has(label.split(".")[0]));
    writeFileSync(join(tmp,"partial"),JSON.stringify([
      Object.fromEntries(same.map(path => [path,sources[path]])),Object.fromEntries(sites)
    ]));
    for (const name of queries.keys()) {
      if (kept.has(name.slice(0,name.lastIndexOf("_")))) writeFileSync(join(tmp,"sql-cache",name+".used"),"");
    }
  }
  for (const [file,contents] of modules) {
    const path = join(tmp,"source",file);
    mkdirSync(dirname(path),{recursive:true});
    writeFileSync(path,contents);
  }
  if (profile) console.error("BWF-CACHE lowered", same.length, "of", key.files.size);
  return all;
}

// Package.project hashes adapted sources. Reuse its result only while its
// original inputs and the installed content-addressed package still exist.
function packageKey(root: string, store: string, modern: boolean) {
  try {
    const hash = createHash("sha256").update(JSON.stringify([root,store,modern]));
    for (const dir of ["libs","src/Bwf"]) {
      for (const name of files(join(root,dir)).sort()) {
        if (/\.(bend|c|js)$/.test(name))
          hash.update(JSON.stringify(name)).update(createHash("sha256").update(readFileSync(name)).digest());
      }
    }
    return hash.digest("hex");
  } catch { return; }
}

function preparePackage(root: string, tmp: string) {
  const {store,modern} = JSON.parse(readFileSync(join(tmp,"plan"),"utf8"));
  if (!store) return;
  const key = packageKey(root,store,modern);
  if (!key) return;
  if (!pkg || pkg.key !== key || !existsSync(pkg.manifest)) {
    const data = run(root, ["Dialect","package",root,store,modern ? "modern" : "legacy"]);
    const [first] = Object.values(JSON.parse(data.toString()));
    if (typeof first !== "string" || key !== packageKey(root,store,modern)) return;
    pkg = {key,data,manifest:join(store,first.split("/")[0],"manifest")};
  }
  writeFileSync(join(tmp,"package"),pkg.data);
}

// View components can check nested forms in other files. Reuse the group
// only as a whole, with its resolved aliases, signatures and OpenAPI forms.
function prepareViews(root: string, tmp: string, api: boolean) {
  const input = readFileSync(join(tmp,"views"));
  if (!Object.keys(JSON.parse(input.toString())).length) return;
  const formFile = join(tmp,"forms");
  if (!api) writeFileSync(formFile,"{}");
  const forms = readFileSync(formFile);
  if (!views?.input.equals(input) || !views.forms.equals(forms)) {
    const output = run(root, ["HtmlSyntax","--views",join(tmp,"views"),formFile,join(root,"scripts/HtmlSyntax/entities.json")]);
    views = { input,forms,output };
  }
  writeFileSync(join(tmp,"rendered"),views.output);
}

export function reusedInputs() {
  if (profile) {
    if (contracts) console.error("BWF-CACHE openapi reused");
    console.error("BWF-CACHE sql", queries.size, "of", queries.size);
  }
  for (const step of ["openapi","dev_package","dev_views","stage_plan","package","views","typed_sql","write_sources","adapt"])
    phase(step,0);
}

export function stage({ root, tmp, api, url }: { root: string, tmp: string, api: boolean, url: string }) {
  const start = performance.now();
  const identity = resolveTools(root,tmp);
  if (api) {
    const manifest = readFileSync(join(tmp, "contracts"));
    const hit = contracts?.manifest.equals(manifest);
    if (contracts && hit) {
      writeFileSync(join(tmp, "generated"), contracts.generated);
      writeFileSync(join(tmp, "forms"), contracts.forms);
    } else {
      writeFileSync(join(tmp,"split-document"),"");
      run(root, ["OpenApi", "--stage", root, tmp]);
      const target = join(tmp,"generated");
      const output: Record<string,[string,string]> = JSON.parse(readFileSync(target,"utf8"));
      const documents = new Map<string,string>();
      const typed: Record<string,string> = {};
      for (const [path,[code,document]] of Object.entries(output)) {
        const name = "BwfDocument_" + digest(path).slice(0,12) + ".bend";
        documents.set(join(dirname(path),name),document);
        if (!code.startsWith("import Base\n")) throw Error("Invalid OpenAPI module for " + path);
        typed[path] = "import Base\nimport ./" + name + " as BwfDocument\n" + code.slice("import Base\n".length);
      }
      const generated = Buffer.from(JSON.stringify(typed));
      writeFileSync(target,generated);
      contracts = { manifest, generated, documents, forms: readFileSync(join(tmp,"forms")) };
    }
    if (profile) console.error("BWF-CACHE openapi", hit ? "reused" : "generated");
  } else contracts = undefined;
  phase("openapi", performance.now() - start);

  const pack = performance.now();
  preparePackage(root,tmp);
  phase("dev_package",performance.now() - pack);
  const render = performance.now();
  prepareViews(root,tmp,api);
  phase("dev_views",performance.now() - render);
  const begin = performance.now();
  const cache = join(tmp, "sql-cache");
  if (schema !== url) {
    queries.clear();
    lowered = undefined;
    schema = url;
  }
  mkdirSync(cache);
  const key = url && identity && sqlInputs(tmp);
  const hit = key && lowered && restoreSql(tmp,key,lowered);
  if (!hit) {
    if (key) writeFileSync(join(tmp,"save-sql"),"");
    for (const [name, contents] of queries) writeFileSync(join(cache, name), contents);
  }
  const positions = run(root, ["Stage", "--prepared", tmp], { DATABASE_URL: url, BWF_QUERY_CACHE: cache });
  // These modules use only Base. Keep them out of pre-dialect SQL snapshots.
  if (contracts) {
    const {base} = JSON.parse(readFileSync(join(tmp,"plan"),"utf8"));
    for (const [path,text] of contracts.documents)
      writeFileSync(join(tmp,"source",relative(base,path)),text,{flag:"wx"});
  }
  writeFileSync(join(tmp, "positions"), positions);
  if (hit) {
    if (profile) console.error("BWF-CACHE sql", queries.size, "of", queries.size);
    phase("stage", performance.now() - begin);
    return;
  }
  lowered = undefined;
  if (key && existsSync(join(tmp,"lowered"))) {
    const directory = join(tmp,"sql-modules");
    const modules = new Map<string,Buffer>();
    for (const file of files(directory)) modules.set(relative(directory,file),readFileSync(file));
    lowered = {key,modules,result:readFileSync(join(tmp,"lowered"))};
  }
  // The metadata tool marks only successful, live entries. Do not accumulate
  // old query revisions when a file is removed or renamed.
  const next = new Map<string, Buffer>();
  let reused = 0;
  for (const name of readdirSync(cache)) {
    if (!name.endsWith(".used")) continue;
    const key = name.slice(0,-5);
    const contents = readFileSync(join(cache,name));
    if (contents.length) next.set(key, contents);
    else if (queries.has(key)) {
      next.set(key, queries.get(key)!);
      reused++;
    }
  }
  queries = next;
  if (profile) console.error("BWF-CACHE sql", reused, "of", next.size);
  phase("stage", performance.now() - begin);
}

export function stamp(path: string) {
  const st = statSync(path, { bigint: true });
  return [path, st.dev, st.ino, st.size, st.mtimeNs, st.ctimeNs].join(":");
}

export function files(path: string): string[] {
  return readdirSync(path, { withFileTypes: true }).flatMap(ent => {
    const file = join(path, ent.name);
    if (ent.isSymbolicLink()) throw Error("Nonstandard asset source");
    return ent.isDirectory() ? files(file) : [file];
  });
}

let previous: string | undefined;
let design: Awaited<ReturnType<typeof import("@tailwindcss/node").__unstable__loadDesignSystem>>;
let inputs = "";
const classes = new Map<string, boolean>();

// Use the installed Tailwind scanner and design system, not a regexp over HTML.
// Custom projects/configurations continue to use their own asset builder.
async function journalInputs(root: string) {
  const css = readFileSync(join(root, "tailwind/app.css"), "utf8");
  const imported = readFileSync(join(root, "examples/canonical/tailwind/journal.css"), "utf8");
  if (process.cwd() !== root || css.trim() !== '@import "tailwindcss" source(none);\n@import "../examples/canonical/tailwind/journal.css";' ||
      imported.trim() !== '@import "@ui-sdk/core/web.css" layer(components);\n@plugin "@tailwindcss/typography";\n@source "../routes";\n@source "../main.bend";') return;
  const sources = ["package-lock.json", "tailwind/app.css", "examples/canonical/tailwind/journal.css",
    "src/Bwf/bwf-auto-refresh.mjs","src/Bwf/bwf-htmx.mjs","src/Bwf/swagger-ui-init.js",
    "node_modules/marked/lib/marked.esm.js","node_modules/dompurify/dist/purify.es.mjs",
    "node_modules/htmx.org/dist/htmx.min.js","node_modules/morphdom/dist/morphdom-esm.js",
    "node_modules/@ui-sdk/web/LICENSE", "node_modules/.bin/tailwindcss",
    ...["tailwindcss","@tailwindcss/typography","@tailwindcss/node","@tailwindcss/oxide","@ui-sdk/core","@ui-sdk/web/browser","swagger-ui-dist"]
      .flatMap(dir => files("node_modules/" + dir))];
  const identity = sources.map(stamp).join("\n");
  // A changed plugin may still be in Bun's module cache. Fall back for this session.
  if (inputs && inputs !== identity) return;
  if (!inputs) {
    const { __unstable__loadDesignSystem } = await import("@tailwindcss/node");
    design = await __unstable__loadDesignSystem(css, { base: join(root,"tailwind") });
    inputs = identity;
  }
  const { Scanner } = await import("@tailwindcss/oxide");
  const base = join(root, "examples/canonical/tailwind");
  const scan = new Scanner({ sources: ["../routes", "../main.bend"].map(pattern => ({base,pattern,negated:false})) });
  const tokens = scan.scan();
  if (!tokens.length) return;
  const hash = createHash("sha256").update(identity);
  for (const candidate of tokens.sort()) {
    if (!classes.has(candidate)) classes.set(candidate,
      candidate.startsWith("--") || design.candidatesToCss([candidate])[0] != null);
    if (classes.get(candidate)) hash.update("\0" + candidate);
  }
  if (classes.size > 50000) classes.clear();
  return hash.digest("hex");
}

function outputs() {
  return ["app.css","marked.mjs","purify.mjs","htmx.min.js","morphdom.mjs","bwf-htmx.mjs","bwf-auto-refresh.mjs",
    ...files("static/swagger-ui").map(s => s.slice(7)), ...files("static/ui-sdk").map(s => s.slice(7))]
    .map(name => stamp("static/" + name)).join("\n");
}

export async function assets(root: string) {
  const key = await journalInputs(root).catch(() => undefined);
  if (key && previous) {
    try {
      if (previous === key + outputs()) {
        if (profile) console.error("BWF-CACHE assets reused");
        return;
      }
    } catch { /* Missing output. Republish it. */ }
  }
  previous = undefined;
  run(root, ["Assets","build",root]);
  if (key && key === await journalInputs(root).catch(() => undefined)) {
    try { previous = key + outputs(); } catch { /* Partial installation. */ }
  }
}
