import { readFileSync, writeFileSync } from "node:fs";

const path = process.argv[2];
let source = readFileSync(path, "utf8");
if (!source.includes('bwf_effect("exchange")') && !source.includes('bwf_effect("server_log")')) process.exit(0);

// Carry each render's owner across the pinned Bend scheduler's IO effects.
const replacements = [
  [
    "function io_push(fun, arg, fresh, io = io_active) {\n  io.runs.push({ fun, arg });",
    "function io_push(fun, arg, fresh, io = io_active, owner = fresh ? 0 : io.owner) {\n  io.runs.push({ fun, arg, owner });",
  ],
  ["const s = io.runs.shift();", "const s = io.runs.shift();\n      io.owner = s.owner;"],
  ["const t = { fd, out, k, more, at };", "const t = { fd, out, k, more, at, owner: io_active.owner };"],
  ["for (const w of todo.filter(due)) {", "for (const w of todo.filter(due)) {\n    io.owner = w.owner;"],
];
if (source.includes("function chan_park(")) {
  replacements.push(
    ["{ io: io_active, cont: k, item, gone: false }", "{ io: io_active, owner: io_active.owner, cont: k, item, gone: false }"],
    ["io_push(w.cont, x, false, w.io);", "io_push(w.cont, x, false, w.io, w.owner);"],
  );
}
for (const [original, replacement] of replacements) {
  if (source.split(original).length !== 2) {
    throw new Error("Check Auto Refresh activation tracking against the installed Bend release");
  }
  source = source.replace(original, replacement);
}
writeFileSync(path, source);
