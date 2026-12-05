const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { fixture, root } = require('./support.cjs');

// Copies sbxw and lib/ into dir, as install.sh lays them out.
function copyInstall(dir) {
    fs.mkdirSync(path.join(dir, 'lib', 'harness'), { recursive: true });
    fs.copyFileSync(path.join(root, 'sbxw'), path.join(dir, 'sbxw'));
    for (const file of fs.readdirSync(path.join(root, 'lib'))) {
        if (file.endsWith('.sh')) fs.copyFileSync(path.join(root, 'lib', file), path.join(dir, 'lib', file));
    }
    for (const file of fs.readdirSync(path.join(root, 'lib', 'harness'))) {
        fs.copyFileSync(path.join(root, 'lib', 'harness', file), path.join(dir, 'lib', 'harness', file));
    }
    return path.join(dir, 'sbxw');
}

test('a third harness is added with one file and one registry line', t => {
    const f = fixture(t, {
        inventory: w => [{ name: 'stubby', agent: 'stub', workspaces: [w] }],
    });
    const copy = path.join(f.dir, 'copy');
    const sbxw = copyInstall(copy);
    const stubLog = path.join(f.dir, 'stub.log');
    fs.writeFileSync(path.join(copy, 'lib', 'harness', 'stub.sh'), [
        'stub_prepare() { printf "prepare %s\\n" "$1" >> "$STUB_LOG"; }',
        'stub_run() { local name=$1; shift; printf "run %s %s\\n" "$name" "$*" >> "$STUB_LOG"; agent_status=3; }',
        '',
    ].join('\n'));
    const registry = path.join(copy, 'lib', 'harness', 'registry.sh');
    fs.writeFileSync(registry, fs.readFileSync(registry, 'utf8')
        .replace('harness_names="opencode copilot"', 'harness_names="opencode copilot stub"'));
    const result = spawnSync('/bin/bash', [sbxw, 'stub', 'stubby', '--', '--fast'], {
        cwd: f.workspace, env: { ...f.env, STUB_LOG: stubLog }, encoding: 'utf8',
    });
    assert.equal(result.status, 3, result.stderr);
    assert.equal(fs.readFileSync(stubLog, 'utf8'), 'prepare stubby\nrun stubby --fast\n');
    assert.deepEqual(f.calls().slice(0, 4).map(c => c[0]), ['ls', 'mcp', 'mcp', 'exec']);
    assert.ok(f.calls().some(c => c[0] === 'mount'));
    assert.ok(f.calls().some(c => c[0] === 'umount'));
});

test('the stub harness is refused when it is not in the registry', t => {
    const f = fixture(t, { inventory: w => [{ name: 'stubby', agent: 'stub', workspaces: [w] }] });
    const result = f.run(['stub', 'stubby']);
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /Unknown command: stub/);
    assert.equal(f.calls().length, 0);
});

test('every registered harness supports gitea and instructions', t => {
    const f = fixture(t);
    const check = `
        source "${path.join(root, 'lib', 'harness', 'registry.sh')}"
        for h in $harness_names; do
            for feature in gitea instructions; do
                if harness_supports "$h" "$feature"; then echo "$h:$feature"; fi
            done
        done`;
    const result = spawnSync('/bin/bash', ['-c', check], { cwd: f.workspace, env: f.env, encoding: 'utf8' });
    assert.equal(result.status, 0, result.stderr);
    assert.deepEqual(result.stdout.trim().split('\n'), [
        'opencode:gitea', 'opencode:instructions',
        'copilot:gitea', 'copilot:instructions',
    ]);
});
