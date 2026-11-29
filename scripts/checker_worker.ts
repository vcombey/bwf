// One compiler session per dev watcher. The cached Book contains only checked
// Base/Bwf definitions, including elaborated bodies and template instances.
import { createHash } from "node:crypto";
import { createInterface } from "node:readline";
import { pathToFileURL } from "node:url";
import { dirname, join } from "node:path";
import { existsSync, realpathSync } from "node:fs";

const moduleURL = (name: string) => pathToFileURL(join(process.argv[2], name)).href;
const Bend = await import(moduleURL("bend.ts"));
const { book_seed, book_err, cli_emit, output_conflicts, path_real } = await import(moduleURL("main.ts"));

type Module = { file: string, ns: string, text: string, start: number, end: number };
let cached: { key: string, book: ReturnType<typeof Bend.book_nil>, names: Set<string> } | undefined;

async function compile(entry: string, output?: string) {
  const book = Bend.book_nil();
  const modules: Module[] = [];
  book.onModule = (file: string, ns: string, text: string, start: number, end: number) =>
    modules.push({ file, ns, text, start, end });
  const seen = new Map<string, string | null>();
  await Bend.book_load(book, entry, "", seen);
  delete book.onModule;
  const checkStart = performance.now();
  const sourceCount = book.order.length;
  // Hash the same bytes the parser consumed. The compiler, Base dialect and
  // package store are fixed for the lifetime of this worker.
  const digest = createHash("sha256");
  const library: string[] = [];
  const application = new Set<string>();
  let closed = true;
  for (const m of modules) {
    const base = m.file === Bend.BASE_BEND;
    const pkg = /^0x[0-9a-f]{32}\//.test(m.ns);
    if (base || pkg) {
      digest.update(JSON.stringify([m.file, m.ns, m.text]));
      for (let i = m.start; i < m.end; i++) {
        const k = book.order[i];
        if (pkg && !k.startsWith(m.ns + ":")) closed = false;
        library.push(k);
      }
    } else {
      for (let i = m.start; i < m.end; i++) application.add(book.order[i]);
    }
  }

  // A law can be declared in one module and filled in another. Such a
  // declaration belongs to the full program and cannot be certified alone.
  const key = digest.digest("hex");
  const reusable = book.hols === 0 && closed && library.length > 0 && !library.some(k => application.has(k));
  const hit = reusable && cached?.key === key;
  if (reusable && !hit) {
    cached = undefined;
    const seed = Bend.book_nil();
    seed.order = library;
    for (const k of library) {
      const decl = { ...book.tlds[k] };
      seed.tlds[k] = decl;
      if (decl.$ === "ADT") for (const ctor of decl.c) seed.ctrs[ctor.k] = ctor;
    }
    try {
      Bend.book_valid(seed);
      if (seed.hols === 0) cached = { key, book: seed, names: new Set(library) };
    } catch {
      // Report errors in their original order, using the full checker below.
    }
  }
  const seed = reusable && cached?.key === key ? cached : undefined;
  if (seed) {
    // Clone mutable declarations before checking an application.
    // Keep the application's original declaration order, including on hits.
    const checked = book_seed(seed.book);
    Object.assign(book.tlds, checked.tlds);
    // Library bodies refer to the instances minted when checking the library.
    // Application calls re-specialize in the original declaration order, where
    // later definitions can still be opaque. Reserve the library instance IDs.
    book.instanceOffsets = new Map(
      Object.entries(checked.tmps).map(([k, instances]) => [k, (instances as Map<string, string>).size])
    );
  }
  Bend.book_valid(book, 0, seed?.names);
  if (book.hols) throw new Error(book.hols + " TODO found in the program");
  if (entry.endsWith("/PROOF.bend")) {
    const laws = join(dirname(entry), "LAWS.bend");
    if (existsSync(laws) && !seen.has(realpathSync(laws)))
      throw new Error("PROOF.bend must import ./LAWS.bend");
  }
  const checkMs = performance.now() - checkStart;
  const result = { checkMs, hit: Boolean(hit && seed), framework: seed ? library.length : 0,
    checked: sourceCount - (hit && seed ? library.length : 0) };
  if (output === undefined) return result;
  const inputs = new Set(seen.keys());
  for (const decl of Object.values(book.tlds) as { i?: string[] }[])
    for (const file of decl.i ?? []) inputs.add(path_real(file));
  const outputs = /\.(mjs|c?js|c|bendtt)$/.test(output) ? [output] : [output, output + ".gpu"];
  for (const path of outputs)
    if (output_conflicts(path, inputs)) throw new Error("output conflicts with compiler input: " + path);
  cli_emit(book, output);
  return result;
}

if (process.argv[3] !== undefined) {
  try {
    const result = await compile(process.argv[3]);
    console.log("Bwf check: checked " + result.checked + " declarations");
  } catch (error) {
    console.error(book_err(error));
    process.exitCode = 1;
  }
} else {
  for await (const line of createInterface({ input: process.stdin })) {
    let reply;
    try {
      const { entry, output } = JSON.parse(line);
      if (typeof output !== "string") throw new Error("Missing compiler output");
      reply = await compile(entry, output);
    } catch (error) {
      reply = { error: book_err(error) };
    }
    console.log("BWF-CHECK " + JSON.stringify(reply));
  }
}
