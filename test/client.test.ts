import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { once } from 'node:events';
import { copyFile, cp, mkdir, mkdtemp, realpath, rm, writeFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import type { IncomingMessage, ServerResponse } from 'node:http';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';
import { createGateway } from '../service/gateway.ts';

const godot = process.env.GODOT_EXE;
const root = fileURLToPath(new URL('../', import.meta.url));

test('Godot client crosses the HTTP boundary and retains its local return', { skip: !godot }, async (t) => {
  const appData = path.join(root, '.local', 'AppData');
  const localAppData = path.join(root, '.local', 'LocalAppData');
  await Promise.all([mkdir(appData, { recursive: true }), mkdir(localAppData, { recursive: true })]);
  const env = { ...process.env, APPDATA: appData, LOCALAPPDATA: localAppData };
  const exec = promisify(execFile);

  await t.test('relocated world loads in a blank host with the school renderer profile', async () => {
    const workspace = await realpath(path.join(root, '.local'));
    const scratch = await mkdtemp(path.join(workspace, 'package-'));
    try {
      await cp(path.join(root, 'worlds', 'helsinki'), path.join(scratch, 'relocated'), { recursive: true });
      await copyFile(path.join(root, 'test', 'package.gd'), path.join(scratch, 'package.gd'));
      await writeFile(path.join(scratch, 'project.godot'), [
        'config_version=5', '[physics]', '3d/physics_engine="Jolt Physics"',
        '[rendering]', 'renderer/rendering_method="mobile"', '',
      ].join('\n'));
      const { stdout, stderr } = await exec(godot!, [
        '--headless', '--xr-mode', 'off', '--path', scratch, '--script', 'res://package.gd',
      ], { cwd: scratch, env, timeout: 15_000, windowsHide: true });
      assert.match(stdout, /Relocated world package: PASS/);
      assert.doesNotMatch(stderr, /SCRIPT ERROR|ERROR:/);
    } finally {
      const resolved = await realpath(scratch);
      assert.equal(path.dirname(resolved), workspace);
      assert.match(path.basename(resolved), /^package-[\w-]+$/);
      await rm(resolved, { recursive: true, force: true });
    }
  });

  for (const scenario of ['normal', 'rollback', 'incompatible', 'offline-return']) {
    await t.test(scenario, async () => {
      const gateway = createGateway();
      const handle = gateway.listeners('request')[0] as (req: IncomingMessage, res: ServerResponse) => void;
      const paths: string[] = [];
      gateway.removeAllListeners('request');
      gateway.on('request', (req, res) => {
        paths.push(`${req.method} ${req.url}`);
        if (scenario === 'rollback' && req.url?.endsWith('/commit')) {
          res.writeHead(503).end();
        } else if (scenario === 'incompatible' && req.url === '/.well-known/spatial-world.json') {
          res.writeHead(200).end(JSON.stringify({ protocolVersion: '99' }));
        } else {
          if (scenario === 'offline-return' && req.url?.endsWith('/commit')) {
            res.once('finish', () => gateway.close());
          }
          handle(req, res);
        }
      });
      gateway.listen(0, '127.0.0.1');
      await once(gateway, 'listening');
      const address = gateway.address();
      assert(address && typeof address !== 'string');
      try {
        const { stdout, stderr } = await exec(godot!, [
          '--headless', '--xr-mode', 'off', '--path', root, '--script', 'res://test/travel.gd', '--', '--desktop',
          `--gateway=http://127.0.0.1:${address.port}`, `--${scenario}`,
        ], { cwd: root, env, timeout: 15_000, windowsHide: true });
        assert.match(stdout, /Travel fixture: PASS/);
        assert.doesNotMatch(stderr, /SCRIPT ERROR|ERROR:/);
        assert.equal(paths[0], 'GET /.well-known/spatial-world.json');
        if (scenario === 'incompatible') {
          assert.equal(paths.length, 1, 'Incompatible manifest created a session');
        } else {
          assert(paths.some((request) => request.endsWith('/commit')));
          assert.equal(paths.some((request) => request.startsWith('DELETE ')), scenario !== 'offline-return');
        }
      } finally {
        if (gateway.listening) await new Promise<void>((resolve) => gateway.close(() => resolve()));
      }
    });
  }

  await t.test('XR Tools rig travels, opens doors by pointer and returns with B/Y', async () => {
    const gateway = createGateway();
    gateway.listen(0, '127.0.0.1');
    await once(gateway, 'listening');
    const address = gateway.address();
    assert(address && typeof address !== 'string');
    try {
      const { stdout, stderr } = await exec(godot!, [
        '--headless', '--xr-mode', 'off', '--path', root, '--script', 'res://test/xr_rig.gd', '--',
        '--desktop', `--gateway=http://127.0.0.1:${address.port}`,
      ], { cwd: root, env, timeout: 15_000, windowsHide: true });
      assert.match(stdout, /RIG PASS/);
      assert.doesNotMatch(stderr, /SCRIPT ERROR|ERROR:/);
    } finally {
      await new Promise<void>((resolve) => gateway.close(() => resolve()));
    }
  });
});
