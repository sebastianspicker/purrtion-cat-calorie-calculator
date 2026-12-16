import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdirSync, mkdtempSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { assertDisposable, outputMarker } from '../../../script/build.mjs';

// The guard is a pure check: these tests never delete anything and only create folders under the system temp folder.
const fakeRepo = () => mkdtempSync(join(tmpdir(), 'purrtion-build-test-'));
const output = repo => join(repo, 'dist', 'web');

test('the build may create its output folder when none exists', () => {
  const repo = fakeRepo();
  assert.doesNotThrow(() => assertDisposable(output(repo), repo));
  mkdirSync(join(repo, 'dist'));
  assert.doesNotThrow(() => assertDisposable(output(repo), repo));
});

test('the build replaces only an output folder that carries its marker', () => {
  const repo = fakeRepo();
  mkdirSync(output(repo), { recursive: true });
  writeFileSync(join(output(repo), 'index.html'), '');
  assert.throws(() => assertDisposable(output(repo), repo), /has no \.purrtion-build-output file/);
  writeFileSync(join(output(repo), outputMarker), '');
  assert.doesNotThrow(() => assertDisposable(output(repo), repo));
});

test('the build refuses any folder other than dist/web', () => {
  const repo = fakeRepo();
  for (const path of [repo, join(repo, 'dist'), join(repo, 'dist', 'web', 'apps'), join(repo, 'src'), join(repo, 'dist', 'other')])
    assert.throws(() => assertDisposable(path, repo), /the build output is/, path);
});

test('the build refuses a linked dist or dist/web, even when the target carries the marker', () => {
  const elsewhere = fakeRepo();
  mkdirSync(join(elsewhere, 'web'));
  writeFileSync(join(elsewhere, 'web', outputMarker), '');

  const linkedDist = fakeRepo();
  symlinkSync(elsewhere, join(linkedDist, 'dist'));
  assert.throws(() => assertDisposable(output(linkedDist), linkedDist), /symbolic link/);

  const linkedOutput = fakeRepo();
  mkdirSync(join(linkedOutput, 'dist'));
  symlinkSync(join(elsewhere, 'web'), output(linkedOutput));
  assert.throws(() => assertDisposable(output(linkedOutput), linkedOutput), /symbolic link/);
});
