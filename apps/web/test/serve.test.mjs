import test from 'node:test';
import assert from 'node:assert/strict';
import { request } from 'node:http';
import { createServer } from 'node:net';
import { once } from 'node:events';
import { readFileSync, symlinkSync, unlinkSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const freePort = async () => {
  const probe = createServer().listen(0, '127.0.0.1');
  await once(probe, 'listening');
  const { port } = probe.address();
  probe.close();
  return port;
};
// Raw path on purpose: fetch() would normalise `..` away before it reaches the server.
const get = (port, path, method = 'GET') => new Promise((done, fail) => {
  request({ host: '127.0.0.1', port, path, method }, res => { res.resume(); done(res); }).on('error', fail).end();
});
const status = async (port, path, method) => (await get(port, path, method)).statusCode;

test('dev server serves the site and nothing outside dist/web', async () => {
  process.env.PORT = String(await freePort());
  process.env.HOST = '0.0.0.0'; // a machine-name variable of some shells: must not move the server off the loopback address
  const { serve } = await import('../../../script/serve.mjs');
  const server = serve();
  await once(server, 'listening');
  const link = fileURLToPath(new URL('../../../dist/web/escape.json', import.meta.url));
  try { unlinkSync(link); } catch { /* no leftover link from an interrupted run */ }
  symlinkSync(fileURLToPath(new URL('../../../package.json', import.meta.url)), link);
  try {
    const port = server.address().port;
    assert.equal(server.address().address, '127.0.0.1');
    assert.equal(await status(port, '/'), 200);
    // The one request that really points at a file outside the site (the repository's package.json): refused by the path
    // check itself (403), before the file system is asked. The others never leave dist/web and are simply not found.
    assert.equal(await status(port, '/..%2f..%2fpackage.json'), 403);
    for (const path of ['/../package.json', '/..%2fpackage.json', '/%2e%2e/package.json'])
      assert.ok([403, 404].includes(await status(port, path)), path);
    // A link inside the site to a file outside it passes the path check and is stopped by the resolved-path check.
    assert.equal(await status(port, '/escape.json'), 404, 'symlink out of the site');
    assert.equal(await status(port, '/', 'POST'), 405);
    // The header carries the page's own policy (the meta tag), plus frame-ancestors, which a meta tag cannot set.
    const meta = /http-equiv="Content-Security-Policy" content="([^"]+)"/.exec(readFileSync(new URL('../../../apps/web/index.html', import.meta.url), 'utf8'))[1];
    const header = (await get(port, '/')).headers['content-security-policy'];
    const directives = text => text.split(';').map(part => part.trim()).filter(Boolean).sort();
    assert.deepEqual(directives(header).filter(d => !d.startsWith('frame-ancestors')), directives(meta));
    assert.ok(header.includes("frame-ancestors 'none'"));
  } finally {
    unlinkSync(link);
    server.close();
  }
});
