import { cpSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { basename, dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const template = fileURLToPath(new URL('../templates/application/', import.meta.url));
const usage = 'Usage: bwf new DIRECTORY\nCreate a Bwf project in a new directory.';

function createProject(directory) {
  const destination = resolve(directory);
  const name = basename(destination);
  if (!/^[a-z0-9][a-z0-9_-]*$/i.test(name)) {
    throw new Error('Use letters, numbers, hyphens or underscores for the project name');
  }
  mkdirSync(dirname(destination), { recursive: true });
  try {
    mkdirSync(destination);
  } catch (error) {
    if (error.code === 'EEXIST') throw new Error('The destination already exists: ' + destination);
    throw error;
  }
  try {
    cpSync(template, destination, { recursive: true });
    for (const relativePath of ['README.md', 'openapi.yaml', 'routes/get.bend', 'routes/layout.bend']) {
      const file = join(destination, relativePath);
      writeFileSync(file, readFileSync(file, 'utf8').replaceAll('__BWF_PROJECT_NAME__', name));
    }
  } catch (error) {
    rmSync(destination, { recursive: true, force: true });
    throw error;
  }
  console.log('Created ' + destination);
  console.log("\n  cd '" + directory.replaceAll("'", "'\\''") + "'\n  bwf dev");
}

const args = process.argv.slice(2);
if (args.length === 1 && (args[0] === '--help' || args[0] === '-h')) {
  console.log(usage);
} else if (args.length !== 1 || !args[0] || args[0].startsWith('-')) {
  console.error(usage);
  process.exitCode = 2;
} else {
  try {
    createProject(args[0]);
  } catch (error) {
    console.error('bwf new: ' + error.message);
    process.exitCode = 1;
  }
}
