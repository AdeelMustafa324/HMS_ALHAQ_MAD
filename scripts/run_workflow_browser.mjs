// Start a fresh, memory-only copy for each suite. Do not connect to the user's practice records.
import {spawn} from 'node:child_process';
import {once} from 'node:events';

const suites = {
  consultation: [['test_consultation_web.mjs']],
  care: [['test_practice.mjs', '--ephemeral'], ['test_care_web.mjs']],
  results: [['test_results_web.mjs']],
  billing: [['test_billing_web.mjs']],
  mobile: [['test_mobile_catalog.mjs']],
};
const selection = process.argv.slice(2);
for (const name of selection.length ? selection : ['consultation', 'care', 'results', 'billing']) {
  if (!Object.hasOwn(suites, name)) throw new Error('Choose ' + Object.keys(suites).join(', '));
  const server = spawn(process.execPath, ['scripts/practice_server.mjs', '--ephemeral'],
    {stdio: ['pipe', 'pipe', 'inherit'], windowsHide: true});
  const closed = once(server, 'close');
  try {
    await Promise.race([
      (async () => {
        let log = '';
        // Keep the stream open until the server shuts down.
        for await (const data of server.stdout.iterator({destroyOnReturn: false})) {
          log += data;
          if (log.includes('HMS local practice ready at http://127.0.0.1:5244/')) {
            server.stdout.resume();
            return;
          }
        }
        throw new Error('Unable to start the temporary practice database');
      })(),
      closed.then(() => { throw new Error('The temporary server exited before startup'); }),
    ]);
    for (const [file, ...args] of suites[name]) {
      const test = spawn(process.execPath, ['scripts/' + file, ...args],
        {stdio: 'inherit', windowsHide: true});
      const [code] = await once(test, 'close');
      if (code !== 0) throw new Error('Failed ' + file);
    }
  } finally {
    if (server.exitCode == null && server.stdin.writable) server.stdin.end('stop\n');
    const timeout = setTimeout(() => server.kill(), 10000);
    try { await closed; } finally { clearTimeout(timeout); }
  }
}
