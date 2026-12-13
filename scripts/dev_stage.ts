// Keep one fully prepared project in the dev worker. Only isolated edits can
// reuse it. Failed or ambiguous refreshes go through the ordinary planner.
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { dirname, join, relative } from "node:path";
import { files, phase, profile, resolveTools, reusedInputs, run, stage, stamp, toolchains, type Row } from "./dev_inputs";

type Request = { root: string, entry: string, tmp: string, store: string };
type Inputs = Map<string,string>;
type Snapshot = {
  files: Map<string,Buffer>, positions: Buffer, inputs: Inputs, url: string, api: boolean,
  store: string, manifest?: string, candidates: Map<string,object>, binary: string,
};
type Refresh = { previous: Snapshot, file: string, contents: Buffer };
let saved: Snapshot | undefined;
let pending: { request: Request, inputs?: Inputs, refresh?: Refresh } | undefined;

function snapshot({root,entry}: Request): Inputs | undefined {
  if (process.cwd() !== root || entry !== join(root,"main.bend")) return;
  const paths = readdirSync(root).filter(n => /\.(bend|ya?ml|json|sql)$/.test(n)).map(n => join(root,n));
  for (const dir of ["scripts","src","libs","examples/canonical","tailwind","locales","Web",
    "routes","Controller","View","Model","Migrations","Application"]) {
    const folder = join(root,dir);
    if (existsSync(folder)) paths.push(...files(folder));
  }
  paths.push(...toolchains(root));
  return new Map(paths.map(path => [path,stamp(path)]));
}

// Added and removed files can affect path resolution, even if not previously
// imported. Require an identical file set and at most one modified file.
function changed(before: Inputs, after: Inputs | undefined) {
  if (!after || after.size !== before.size) return;
  let changed = "";
  for (const [file, value] of before) {
    if (!after.has(file)) return;
    if (after.get(file) !== value) {
      if (changed) return;
      changed = file;
    }
  }
  return changed;
}

function capture(request: Request, inputs: Inputs, url: string, api: boolean): Snapshot | undefined {
  const {root,tmp,store} = request;
  const read = (file:string) => JSON.parse(readFileSync(join(tmp,file),"utf8"));
  const plan = read("plan");
  if (plan.base !== root || plan.stage !== join(tmp,"source") || !plan.modern) return;
  const rows: Row[] = plan.files;
  const views = read("views"), forms = read("forms");
  const links: Record<string,string> = {};
  let manifest: string | undefined;
  if (store) {
    for (const [path,address] of Object.entries(read("links")) as [string,string][]) {
      links[join(root,relative(plan.stage,path))] = address;
      manifest = join(store,address.split("/")[0],"manifest");
    }
    if (!manifest || !existsSync(manifest)) return;
  }
  const blocked = new Set<string>();
  for (const [path,source,,records,aliases] of rows) {
    if (!inputs.has(path) && !(path.endsWith("/routes") && existsSync(path))) return;
    if (path.endsWith(".css")) return;
    // A SQL projection or a component can depend on another file's declarations.
    const sql = records.length || source.includes("Bwf.Db");
    if (sql) blocked.add(path);
    for (const dep of Object.values(aliases)) {
      if (sql || views[path]) blocked.add(dep);
    }
  }
  const candidates = new Map<string,object>();
  for (const [path,old,,,aliases] of rows) {
    if (!path.endsWith(".bend") || blocked.has(path) || !/^(examples\/canonical\/)?routes\//.test(relative(root,path))) continue;
    const imported = views[path]?.[0].functions.filter((n:string) => n.includes("."));
    candidates.set(path,{root,path,old,aliases,imported,links,forms});
  }
  if (!candidates.size || changed(inputs,snapshot(request)) !== "") return;
  const tree = new Map(files(plan.stage).map(path => [relative(plan.stage,path),readFileSync(path)]));
  const binary = run(root,["DevModule","--binary"]).toString().trim();
  return {files:tree,positions:readFileSync(join(tmp,"positions")),inputs,url,api,store,manifest,candidates,binary};
}

function refresh(request: Request, previous: Snapshot, inputs: Inputs): Refresh | undefined {
  const {root,tmp,store} = request;
  if (previous.store !== store || (previous.manifest && !existsSync(previous.manifest))) return;
  const path = changed(previous.inputs,inputs);
  if (!path) return;
  const input = previous.candidates.get(path), file = relative(root,path);
  if (!input || !previous.files.has(file)) return;
  const output = join(tmp,"module"), payload = join(tmp,"refresh");
  writeFileSync(payload,JSON.stringify({...input,output}));
  const result = Bun.spawnSync([previous.binary,payload],{stdout:"pipe",stderr:"pipe",timeout:120000});
  if (!result.success || !existsSync(output) || changed(inputs,snapshot(request)) !== "") return;
  return {previous,file,contents:readFileSync(output)};
}

function full(request: Request) {
  const {root,tmp,entry,store} = request;
  resolveTools(root,tmp);
  return run(root,["SqlSyntax","--plan",root,entry,join(tmp,"source"),tmp,"modern",store]);
}

export function plan(request: Request) {
  const {tmp} = request;
  const previous = saved;
  saved = pending = undefined;
  let inputs: Inputs | undefined, hit: Refresh | undefined;
  try {
    inputs = snapshot(request);
    if (previous && inputs) hit = refresh(request,previous,inputs);
  } catch { /* Untrackable input or unavailable tool. */ }
  const result = hit ? JSON.stringify([join(tmp,"source/main.bend"),!!hit.previous.url,hit.previous.api]) : full(request);
  writeFileSync(join(tmp,"result"),result);
  pending = {request,inputs,refresh:hit};
}

export function prepare(input: Parameters<typeof stage>[0]) {
  const {tmp,url,api} = input;
  const job = pending;
  pending = undefined;
  if (!job || job.request.tmp !== tmp) throw Error("Missing development source plan");
  const {request,inputs,refresh} = job;
  if (refresh && inputs) {
    const start = performance.now();
    const {previous,file,contents} = refresh;
    if (url === previous.url && api === previous.api && changed(inputs,snapshot(request)) === "") {
      previous.files.set(file,contents);
      for (const [name,data] of previous.files) {
        const path = join(tmp,"source",name);
        mkdirSync(dirname(path),{recursive:true});
        writeFileSync(path,data);
      }
      writeFileSync(join(tmp,"positions"),previous.positions);
      previous.inputs = inputs;
      saved = previous;
      reusedInputs();
      if (profile) console.error("BWF-CACHE stage",file);
      phase("stage",performance.now()-start);
      return;
    }
    full(request);
  }
  stage(input);
  if (inputs) {
    try { saved = capture(request,inputs,url,api); }
    catch { /* An incomplete snapshot cannot be reused. */ }
  }
}
