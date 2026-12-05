const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { fixture } = require('./support.cjs');

const creates = f => f.calls().filter(c => c[0] === 'create');
const runs = f => f.calls().filter(c => c[0] === 'run');
const profileFile = (f, name) => path.join(f.dir, 'xdg', 'sbxw', 'profiles', `${name}.env`);
const workspaceSandbox = (w, extra = {}) => ({
    name: 'work', agent: 'opencode', workspaces: [w], status: 'stopped', last_used_at: '2026-11-01T10:00:00Z', ...extra,
});

test('--new names a second sandbox for a folder that already has one with a suffix', t => {
    const f = fixture(t, {
        inventory: w => [{ name: 'project-folder', agent: 'opencode', workspaces: [w] }],
    });
    const result = f.run(['opencode', '--new'], '\n');
    assert.equal(result.status, 0, result.stderr);
    assert.match(result.stderr, /Sandbox name \[project-folder-2\]: /);
    assert.deepEqual(creates(f)[0], ['create', '--name', 'project-folder-2', 'opencode', f.workspace]);
});

test('--new with a name that is taken adds a suffix and says so', t => {
    const f = fixture(t, { inventory: () => [{ name: 'dev', agent: 'copilot' }] });
    const result = f.run(['opencode', 'Dev', '--new']);
    assert.equal(result.status, 0, result.stderr);
    assert.match(result.stderr, /Name 'dev' is taken, so the new sandbox is 'dev-2'/);
    assert.deepEqual(creates(f)[0], ['create', '--name', 'dev-2', 'opencode', f.workspace]);
});

test('--new with a free name uses the name as it is', t => {
    const f = fixture(t, { inventory: () => [] });
    assert.equal(f.run(['copilot', 'Fresh', '--new']).status, 0);
    assert.deepEqual(creates(f)[0], ['create', '--name', 'fresh', 'copilot', f.workspace]);
});

test('opening from a folder reopens its sandbox without a prompt', t => {
    const f = fixture(t, { inventory: w => [workspaceSandbox(w)] });
    const result = f.run(['opencode']);
    assert.equal(result.status, 0, result.stderr);
    assert.ok(!/Sandbox name/.test(result.stderr));
    assert.equal(creates(f).length, 0);
    assert.equal(runs(f)[0][2], 'work');
});

test('when a folder has several sandboxes of one agent, the most recently used opens', t => {
    const f = fixture(t, {
        inventory: w => [
            workspaceSandbox(w, { name: 'older', last_used_at: '2026-10-01T09:00:00Z' }),
            workspaceSandbox(w, { name: 'newer', last_used_at: '2026-11-20T09:00:00Z' }),
        ],
    });
    assert.equal(f.run(['opencode']).status, 0);
    assert.equal(runs(f)[0][2], 'newer');
});

test('--new skips the reopen and prompts with a free name from the folder', t => {
    const f = fixture(t, { inventory: w => [workspaceSandbox(w, { name: 'project-folder' })] });
    const result = f.run(['opencode', '--new'], '\n');
    assert.equal(result.status, 0, result.stderr);
    assert.deepEqual(creates(f)[0], ['create', '--name', 'project-folder-2', 'opencode', f.workspace]);
});

test('a folder sandbox of another agent is not reopened', t => {
    const f = fixture(t, {
        inventory: w => [{ name: 'cp', agent: 'copilot', workspaces: [w] }],
    });
    assert.equal(f.run(['opencode'], '\n').status, 0);
    assert.deepEqual(creates(f)[0], ['create', '--name', 'project-folder', 'opencode', f.workspace]);
});

test('--no-folder never reopens a sandbox from the folder', t => {
    const f = fixture(t, { inventory: w => [workspaceSandbox(w)] });
    assert.equal(f.run(['opencode', '--no-folder'], 'Loose\n').status, 0);
    assert.deepEqual(creates(f)[0], ['create', '--name', 'loose', 'opencode']);
});

test('--new with a name is refused for attach, and --new is refused for ls', t => {
    const f = fixture(t);
    for (const args of [['attach', 'Project-A', '/tmp', '--new'], ['ls', '--new']]) {
        const result = f.run(args);
        assert.notEqual(result.status, 0);
        assert.match(result.stderr, /--new applies only|takes no arguments/);
    }
    assert.equal(f.calls().length, 0);
});

test('SBXW_HERDR=1 starts the agent with HERDR_AGENT on that command only', t => {
    const f = fixture(t, { config: 'SBXW_HERDR=1\n' });
    assert.equal(f.run(['opencode', 'Project-A']).status, 0);
    const env = f.sbxEnv();
    assert.equal(env.find(e => e.args[0] === 'run').herdr, 'opencode');
    assert.ok(env.filter(e => e.args[0] !== 'run').every(e => e.herdr === null));
});

test('SBXW_HERDR=1 also names Copilot, on its exec that starts the agent', t => {
    const f = fixture(t, { inventory: w => [{ name: 'cp', agent: 'copilot', workspaces: [w] }], config: 'SBXW_HERDR=1\n' });
    assert.equal(f.run(['copilot', 'cp']).status, 0);
    const start = f.sbxEnv().filter(e => e.args[0] === 'exec' && e.args.includes('--yolo')).at(-1);
    assert.equal(start.herdr, 'copilot');
    assert.ok(start.args.includes('copilot'));
});

test('HERDR_ENV in the environment does not set HERDR_AGENT', t => {
    const f = fixture(t, { env: { HERDR_ENV: '1' } });
    assert.equal(f.run(['opencode', 'Project-A']).status, 0);
    assert.ok(f.sbxEnv().every(e => e.herdr === null));
});

test('without SBXW_HERDR no HERDR_AGENT is set', t => {
    const f = fixture(t);
    assert.equal(f.run(['opencode', 'Project-A']).status, 0);
    assert.ok(f.sbxEnv().every(e => e.herdr === null));
});

test('--save-profile writes the launch options and makes no sandbox call', t => {
    const f = fixture(t);
    const result = f.run(['opencode', '--save-profile', 'work', '--gitea', '--model', 'openrouter/openai/gpt-5']);
    assert.equal(result.status, 0, result.stderr);
    assert.equal(fs.readFileSync(profileFile(f, 'work'), 'utf8'),
        'agent=opencode\nno-folder=false\ngitea=true\nmodel=openrouter/openai/gpt-5\n');
    assert.equal(f.calls().length, 0);
});

test('--profile launches with the saved agent and options', t => {
    const f = fixture(t, { inventory: w => [{ name: 'cp', agent: 'copilot', workspaces: [w] }] });
    fs.mkdirSync(path.dirname(profileFile(f, 'helper')), { recursive: true });
    fs.writeFileSync(profileFile(f, 'helper'), 'agent=copilot\nno-folder=false\ngitea=false\n');
    const result = f.run(['--profile', 'helper', 'cp']);
    assert.equal(result.status, 0, result.stderr);
    assert.equal(f.agentRuns().length, 1);
    assert.equal(f.calls().filter(c => c[0] === 'run').length, 0);
});

test('--model on the command line overrides the profile model', t => {
    const f = fixture(t, { version: 'opencode v2.1.3' });
    fs.mkdirSync(path.dirname(profileFile(f, 'pro')), { recursive: true });
    fs.writeFileSync(profileFile(f, 'pro'), 'agent=opencode\nmodel=openrouter/from/profile\n');
    assert.equal(f.run(['--profile', 'pro', 'Project-A', '--model', 'openrouter/from/cli']).status, 0);
    const config = JSON.parse(f.calls().filter(c => c[0] === 'run').at(-1).find(a => a.startsWith('OPENCODE_CONFIG_CONTENT=')).slice('OPENCODE_CONFIG_CONTENT='.length));
    assert.equal(config.model, 'openrouter/from/cli');
});

test('a profile model applies when no --model is given', t => {
    const f = fixture(t, { version: 'opencode v2.1.3' });
    fs.mkdirSync(path.dirname(profileFile(f, 'pro')), { recursive: true });
    fs.writeFileSync(profileFile(f, 'pro'), 'agent=opencode\nmodel=openrouter/from/profile\n');
    assert.equal(f.run(['--profile', 'pro', 'Project-A']).status, 0);
    const config = JSON.parse(f.calls().filter(c => c[0] === 'run').at(-1).find(a => a.startsWith('OPENCODE_CONFIG_CONTENT=')).slice('OPENCODE_CONFIG_CONTENT='.length));
    assert.equal(config.model, 'openrouter/from/profile');
});

test('--model changes the Copilot model in its settings', t => {
    const f = fixture(t, { inventory: w => [{ name: 'cp', agent: 'copilot', workspaces: [w] }] });
    assert.equal(f.run(['copilot', 'cp', '--model', 'claude-sonnet']).status, 0);
    assert.equal(JSON.parse(fs.readFileSync(f.copilotSettings, 'utf8')).model, 'claude-sonnet');
});

test('a profile gitea flag applies when the sandbox is created', t => {
    const f = fixture(t, { inventory: () => [], env: { GITEA_HOST: 'git.example.com' } });
    fs.mkdirSync(path.dirname(profileFile(f, 'dev')), { recursive: true });
    fs.writeFileSync(profileFile(f, 'dev'), 'agent=opencode\ngitea=true\n');
    assert.equal(f.run(['--profile', 'dev', 'Dev']).status, 0);
    assert.ok(creates(f)[0].includes('--kit'));
});

for (const [title, args, file, message] of [
    ['--profile needs a name', ['--profile'], null, /--profile needs a profile name/],
    ['--profile must come first', ['opencode', 'Project-A', '--profile', 'x'], null, /must come first/],
    ['missing profile', ['--profile', 'nope'], null, /No profile named nope/],
    ['invalid profile name', ['--profile', '../x'], null, /Invalid profile name/],
    ['unknown profile key', ['--profile', 'k'], 'agent=opencode\nprovider=openrouter\n', /Unknown profile key/],
    ['profile without an agent', ['--profile', 'k'], 'gitea=true\n', /has no agent/],
    ['unknown agent in profile', ['--profile', 'k'], 'agent=codex\n', /Unknown agent/],
    ['profile flag not boolean', ['--profile', 'k'], 'agent=opencode\ngitea=yes\n', /must be true or false/],
    ['profile model with shell syntax', ['--profile', 'k'], 'agent=opencode\nmodel=$(touch MARK)\n', /not allowed|Invalid line/],
    ['profile line without equals', ['--profile', 'k'], 'agent opencode\n', /Invalid line/],
    ['profile with a name in it', ['--profile', 'k', 'Project-A'], 'agent=opencode\nname=x\n', /Unknown profile key/],
    ['save-profile with a sandbox name', ['opencode', 'Project-A', '--save-profile', 'p'], null, /does not store a sandbox name/],
    ['save-profile with a bad name', ['opencode', '--save-profile', 'Bad Name'], null, /Invalid profile name/],
    ['model with spaces', ['opencode', 'Project-A', '--model', 'a b'], null, /not allowed/],
    ['model without value', ['opencode', 'Project-A', '--model'], null, /--model needs a model name/],
    ['model on ls', ['ls', '--model', 'x'], null, /takes no arguments/],
    ['save-profile on attach', ['attach', 'Project-A', '/tmp', '--save-profile', 'p'], null, /applies only to opencode/],
]) {
    test(`fails safely before any sandbox change: ${title}`, t => {
        const f = fixture(t);
        if (file !== null) {
            fs.mkdirSync(path.dirname(profileFile(f, 'k')), { recursive: true });
            fs.writeFileSync(profileFile(f, 'k'), file);
        }
        const result = f.run(args);
        assert.notEqual(result.status, 0);
        assert.match(result.stderr, message);
        assert.ok(!f.calls().some(c => ['create', 'run', 'mount', 'rm', 'exec'].includes(c[0])));
        assert.ok(!fs.existsSync(path.join(f.workspace, 'MARK')));
    });
}

test('help describes --new, --model, --profile, --save-profile, and SBXW_HERDR', t => {
    const f = fixture(t);
    const result = f.run(['--help']);
    assert.equal(result.status, 0, result.stderr);
    for (const word of ['--new', '--model', '--profile', '--save-profile', 'SBXW_HERDR', 'sbxw/profiles']) {
        assert.ok(result.stdout.includes(word), `help should mention ${word}`);
    }
});
