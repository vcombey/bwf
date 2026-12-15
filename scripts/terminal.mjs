// Present the existing JSON Lines stream on interactive terminals only.
import { spawn } from 'node:child_process';
import { createInterface } from 'node:readline';
import { basename } from 'node:path';

const [verbose, command, ...args] = process.argv.slice(2);
const color = (code, value) => process.env.NO_COLOR === undefined ? '\x1b[' + code + 'm' + value + '\x1b[0m' : value;
const start = performance.now();
const elapsed = since => Math.round(performance.now() - since) + ' ms';
const project = basename(process.env.BWF_PROJECT_ROOT).replace(/[\x00-\x1f\x7f]/g, '?');
console.log('\n  ' + color('1;36', 'BWF ' + process.env.BWF_VERSION) + '   ' + project + '\n');
const child = spawn(command, args, {stdio:['inherit', 'pipe', 'pipe'], detached:true});
for (const signal of ['SIGINT', 'SIGTERM', 'SIGHUP']) {
  process.on(signal, () => {
    try { process.kill(-child.pid, signal); } catch (error) { if (error.code !== 'ESRCH') throw error; }
  });
}
let building, change, ready = false;
function compiled() {
  console.log('  ' + color(32, '✓') + ' ' + (change || 'Compiled') + ' in ' + elapsed(building ?? start));
  change = building = undefined;
}
createInterface({input: child.stderr}).on('line', line => {
  if (line.startsWith('Bwf edit: ')) {
    change = line.slice(10).replace(/[\x00-\x1f\x7f]/g, '?');
    building = performance.now();
    return;
  }
  if (line === 'Bwf assets: ready') return compiled();
  if (line === 'Bwf dev: compiling application' && !change) building = performance.now();
  if (verbose !== '1' && /^(Bwf typecheck:|Bwf dev: (started |spawned |compiling application|starting without PostgreSQL))/.test(line)) return;
  console.error('  ' + line);
});
createInterface({input: child.stdout}).on('line', line => {
  let event;
  try { event = JSON.parse(line); } catch { console.log(line); return; }
  if (event?.event_name === 'server.listening') {
    compiled();
    if (!ready) {
      console.log('  ' + color(32, '✓') + ' Ready in ' + elapsed(start));
      console.log('  ➜ Local   ' + color('1;36', 'http://127.0.0.1:' + event['server.port'] + '/') + '\n');
      ready = true;
    }
  } else if (event?.event_name === 'http.request.completed') {
    const status = event['http.response.status_code'];
    console.log('  ' + new Date().toLocaleTimeString() + '  ' + event['http.request.method'] + '  ' +
      (event['http.route'] ?? '—') + '  ' + color(status >= 400 ? 31 : 32, status) + '  ' + event.duration_ms + ' ms');
  } else if (event?.event_name === 'server.error' || event?.event_name === 'http.request.interrupted') {
    console.error('  ' + color(31, event['error.type'] ?? event.event_name));
  } else console.log(line);
});
child.on('close', (code, signal) => { process.exitCode = code ?? (signal === 'SIGINT' ? 130 : 1); });
