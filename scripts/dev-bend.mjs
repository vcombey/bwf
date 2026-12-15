// Adapt only the TCP.listen effect of the pinned development compiler. Both
// the incremental checker and the stock compiler read the same effect files.
// The published BendHub package and production compiler stay byte-identical.
import { existsSync, linkSync, mkdirSync, mkdtempSync, readFileSync, readdirSync,
  renameSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { dirname, join, basename } from 'node:path';
import { createHash } from 'node:crypto';

const [compiler, checker] = process.argv.slice(2);
const source = dirname(dirname(compiler));
const key = createHash('sha256').update(readFileSync(import.meta.filename))
  .update(basename(checker || 'stock')).digest('hex').slice(0, 16);
const destination = source + '-dev-' + key;
if (!existsSync(destination)) {
  const tmp = mkdtempSync(destination + '.');
  try {
    mkdirSync(join(tmp, 'bin'));
    linkSync(compiler, join(tmp, 'bin/bend'));
    const lib = join(tmp, 'bend2');
    mkdirSync(join(lib, 'effs'), {recursive: true});
    linkSync(join(source, 'bend2/base.bend'), join(lib, 'base.bend'));
    if (checker) {
      for (const file of readdirSync(checker).filter(p => p.endsWith('.ts')))
        linkSync(join(checker, file), join(lib, file));
    }
    for (const file of readdirSync(join(source, 'bend2/effs'))) {
      const from = join(source, 'bend2/effs', file);
      const to = join(lib, 'effs', file);
      if (file !== 'tcp_listen.js' && file !== 'tcp_listen.c') {
        symlinkSync('../../../' + basename(source) + '/bend2/effs/' + file, to);
        continue;
      }
      const js = file.endsWith('.js');
      const marker = js ? '  const fd = sys.socket(2, 1, 0);' : '  int fd = socket(AF_INET, SOCK_STREAM, 0);';
      const original = readFileSync(from, 'utf8');
      if (original.split(marker).length !== 2) throw Error('Check TCP.listen against the pinned Bend compiler');
      const adopt = js ? `
  if (process.env.BWF_DEV_LISTENER === "4" && host === "127.0.0.1" && Number(port) === Number(process.env.BWF_PORT)) {
    delete process.env.BWF_DEV_LISTENER;
    if (sys.fcntl(4, 2, 1) < 0) return io_fail(sys.errno());
    return io_done(4);
  }
` : `
  const char *inherited = getenv("BWF_DEV_LISTENER");
  if (inherited && !strcmp(inherited, "4")) {
    struct sockaddr_in local;
    socklen_t size = sizeof(local);
    if (!getsockname(4, (struct sockaddr *)&local, &size) && local.sin_family == AF_INET
        && at.sin_addr.s_addr == local.sin_addr.s_addr && at.sin_port == local.sin_port) {
      unsetenv("BWF_DEV_LISTENER");
      fcntl(4, F_SETFD, FD_CLOEXEC);
      return io_done(e, io_hand(4));
    }
  }
`;
      writeFileSync(to, original.replace(marker, adopt + marker));
    }
    try { renameSync(tmp, destination); }
    catch (error) { if (!existsSync(destination)) throw error; }
  } finally {
    if (existsSync(tmp)) rmSync(tmp, {recursive:true});
  }
}
console.log(join(destination, 'bin/bend'));
