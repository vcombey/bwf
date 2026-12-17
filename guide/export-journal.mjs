// Build the explorer and the standalone download from the same Journal checkout.
import { journalIndex } from './journal-lsp.mjs'
import { execFileSync } from 'node:child_process'
import { lstatSync, readFileSync, readdirSync, writeFileSync } from 'node:fs'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const journal = join(root, 'examples/canonical')
const output = resolve(process.argv[2])

// Verify the sample data before offering the project for download.
execFileSync(join(root, 'scripts/bwf'), ['db', 'check'], { cwd: root, stdio: 'inherit' })

// Run the normal generator against the local framework, including DB projections.
execFileSync(join(root, 'scripts/bwf-compile'), [root, 'check', 'examples/canonical/main.bend', '', 'native', '0', '0'], {
  cwd: root, stdio: 'inherit', env: { ...process.env, BWF_PROJECT_ROOT: root },
})

// Keep private configuration, build caches and third-party assets out of both exports.
function sources(dir, extension) {
  return readdirSync(join(journal, dir), { withFileTypes: true }).flatMap(entry => {
    if (entry.name.startsWith('.')) return []
    const path = join(dir, entry.name)
    if (entry.isDirectory()) return sources(path, extension)
    return entry.isFile() && path.endsWith(extension) ? [path] : []
  })
}
const paths = [
  'main.bend', 'Fixtures.sql', 'openapi.yaml', 'Config.bend', 'messages.mf2.json', 'LAWS.bend', 'PROOF.bend',
  ...sources('routes', '.bend'), ...sources('components', '.bend'), ...sources('Model', '.bend'), ...sources('Migrations', '.sql'),
  'Gen/Types.bend', 'Gen/Db.openapi.yaml', 'Gen/Layout.bend', 'Gen/Messages.bend', 'Gen/PageRouter.bend', 'Gen/Routes.bend',
  'static/journal.mjs', 'tailwind/app.css', 'tailwind/journal.css', 'README.md', 'package.json',
]
const archive = [...paths, '.bwf-project', '.gitignore', 'package-lock.json']
for (const path of archive) {
  if (!lstatSync(join(journal, path)).isFile()) throw new Error('Expected a Journal source file at ' + path)
}
const files = Object.fromEntries(paths.map(path => [path, readFileSync(join(journal, path), 'utf8')]))
const navigation = await journalIndex(root, files)
writeFileSync(join(output, 'journal.json'), JSON.stringify({ files, navigation }))
execFileSync('tar', ['-czf', join(output, 'journal.tar.gz'), ...archive.map(path => 'canonical/' + path)], {
  cwd: dirname(journal), env: { ...process.env, COPYFILE_DISABLE: '1' },
})
