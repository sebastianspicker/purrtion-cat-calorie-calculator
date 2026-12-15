import test from 'node:test';
import assert from 'node:assert/strict';
import { request } from 'node:http';
import { createServer } from 'node:net';
import { once } from 'node:events';
import { symlinkSync, unlinkSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const freePort = async () => {
  const probe = createServer().listen(0, '127.0.0.1');
  await once(probe, 'listening');
  const { port } = probe.address();
  probe.close();
  return port;
};
// Raw path on purpose: fetch() would normalise `..` away before it reaches the server.
const status = (port, path) => new Promise((done, fail) => {
  request({ host: '127.0.0.1', port, path }, res => { res.resume(); done(res.statusCode); }).on('error', fail).end();
});

test('dev server serves the site and nothing outside dist/web', async () => {
  process.env.PORT = String(await freePort());
  const { serve } = await import('../../../script/serve.mjs');
  const server = serve();
  await once(server, 'listening');
  const link = fileURLToPath(new URL('../../../dist/web/escape.json', import.meta.url));
  try { unlinkSync(link); } catch { /* no leftover link from an interrupted run */ }
  symlinkSync(fileURLToPath(new URL('../../../package.json', import.meta.url)), link);
  try {
    const port = server.address().port;
    assert.equal(await status(port, '/'), 200);
    for (const path of ['/../package.json', '/..%2fpackage.json', '/%2e%2e/package.json', '/..%2f..%2fpackage.json'])
      assert.ok([403, 404].includes(await status(port, path)), path);
    assert.equal(await status(port, '/escape.json'), 404, 'symlink out of the site');
  } finally {
    unlinkSync(link);
    server.close();
  }
});
