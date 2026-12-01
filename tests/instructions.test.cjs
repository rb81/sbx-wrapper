const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { fixture } = require('./support.cjs');

function folder(f, name) {
    const dirPath = path.join(f.dir, name);
    fs.mkdirSync(dirPath, { recursive: true });
    return fs.realpathSync(dirPath);
}

function write(file, text) {
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, text);
}

const mounts = f => f.calls().filter(c => c[0] === 'mount');
const umounts = f => f.calls().filter(c => c[0] === 'umount');
const runs = f => f.calls().filter(c => c[0] === 'run');

// The read-only mount of the generated folder, and the folder it names.
function generated(f) {
    const mount = mounts(f).find(c => c[2].endsWith(':ro'));
    assert.ok(mount, 'a read-only instructions mount');
    const dir = mount[2].slice(0, -':ro'.length).split(':')[0];
    return { dir, file: path.join(dir, 'AGENTS.md') };
}

function openCodeConfig(f) {
    const arg = runs(f).at(-1).find(a => a.startsWith('OPENCODE_CONFIG_CONTENT='));
    return JSON.parse(arg.slice('OPENCODE_CONFIG_CONTENT='.length));
}

test('file mode mounts a generated copy read-only and never the source folder', t => {
    const f = fixture(t);
    const src = folder(f, 'guide');
    write(path.join(src, 'AGENTS.md'), 'Be kind.\n');
    const result = f.run(['opencode', 'Project-A', '--instructions', src]);
    assert.equal(result.status, 0, result.stderr);
    const { dir, file } = generated(f);
    assert.ok(dir.startsWith(path.join(f.dir, 'cache')), 'generated under the cache folder');
    assert.equal(fs.readFileSync(file, 'utf8'), 'Be kind.\n');
    assert.deepEqual(mounts(f).filter(c => c[2].includes(src)), []);
    assert.deepEqual(umounts(f).map(c => c[2]), [dir]);
    assert.deepEqual(f.record().attachments, []);
});

test('OpenCode is told to read the generated file', t => {
    const f = fixture(t);
    const src = folder(f, 'guide');
    write(path.join(src, 'AGENTS.md'), 'Rules.\n');
    assert.equal(f.run(['opencode', 'Project-A', '--instructions', src]).status, 0);
    const { file } = generated(f);
    const config = openCodeConfig(f);
    assert.deepEqual(config.instructions, [file]);
    assert.equal(config.model, 'openrouter/anthropic/claude-haiku-5.5');
});

test('tree mode combines every AGENTS.md below the folder in path order', t => {
    const f = fixture(t);
    const src = folder(f, 'repo');
    write(path.join(src, 'AGENTS.md'), 'root\n');
    write(path.join(src, 'b', 'AGENTS.md'), 'bee\n');
    write(path.join(src, 'a', 'AGENTS.md'), 'ay\n');
    write(path.join(src, 'a', 'notes.md'), 'not included\n');
    const result = f.run(['opencode', 'Project-A', '--instructions', src, '--instructions-mode', 'tree']);
    assert.equal(result.status, 0, result.stderr);
    assert.equal(fs.readFileSync(generated(f).file, 'utf8'),
        '<!-- AGENTS.md -->\nroot\n\n<!-- a/AGENTS.md -->\nay\n\n<!-- b/AGENTS.md -->\nbee\n\n');
});

test('the default mode is file, so only the top AGENTS.md is used', t => {
    const f = fixture(t);
    const src = folder(f, 'repo');
    write(path.join(src, 'AGENTS.md'), 'top\n');
    write(path.join(src, 'sub', 'AGENTS.md'), 'sub\n');
    assert.equal(f.run(['opencode', 'Project-A', '--instructions', src]).status, 0);
    assert.equal(fs.readFileSync(generated(f).file, 'utf8'), 'top\n');
});

test('each launch regenerates the file from the current source', t => {
    const f = fixture(t);
    const src = folder(f, 'guide');
    write(path.join(src, 'AGENTS.md'), 'first\n');
    assert.equal(f.run(['opencode', 'Project-A', '--instructions', src]).status, 0);
    const { file } = generated(f);
    write(path.join(src, 'AGENTS.md'), 'second\n');
    assert.equal(f.run(['opencode', 'Project-A', '--instructions', src]).status, 0);
    assert.equal(fs.readFileSync(file, 'utf8'), 'second\n');
});

test('Copilot receives the generated folder in COPILOT_CUSTOM_INSTRUCTIONS_DIRS', t => {
    const f = fixture(t, { inventory: w => [{ name: 'cp', agent: 'copilot', workspaces: [w] }] });
    const src = folder(f, 'guide');
    write(path.join(src, 'AGENTS.md'), 'Copilot rules.\n');
    const result = f.run(['copilot', 'cp', '--instructions', src]);
    assert.equal(result.status, 0, result.stderr);
    const { dir, file } = generated(f);
    const exec = f.calls().filter(c => c[0] === 'exec' && c[1] === '-it').at(-1);
    const at = exec.indexOf(`COPILOT_CUSTOM_INSTRUCTIONS_DIRS=${dir}`);
    assert.ok(at > 0 && exec[at - 1] === '-e', 'passed with -e');
    assert.equal(fs.readFileSync(file, 'utf8'), 'Copilot rules.\n');
});

test('without --instructions, no instructions are mounted or configured', t => {
    const f = fixture(t);
    assert.equal(f.run(['opencode', 'Project-A']).status, 0);
    assert.equal(mounts(f).length, 0);
    assert.ok(!('instructions' in openCodeConfig(f)));
});

for (const [title, args, setup, message] of [
    ['file mode without AGENTS.md', ['opencode', 'Project-A', '--instructions', 'EMPTY'], null, /No AGENTS.md in/],
    ['tree mode without any AGENTS.md', ['opencode', 'Project-A', '--instructions', 'EMPTY', '--instructions-mode', 'tree'], null, /No AGENTS.md below/],
    ['unknown mode', ['opencode', 'Project-A', '--instructions', 'EMPTY', '--instructions-mode', 'all'], null, /must be file or tree/],
    ['mode without a path', ['opencode', 'Project-A', '--instructions-mode', 'tree'], null, /needs --instructions PATH/],
    ['path with a colon', ['opencode', 'Project-A', '--instructions', 'a:b'], null, /cannot contain ':'/],
    ['path that is not a folder', ['opencode', 'Project-A', '--instructions', '/no/such/folder'], null, /Not a folder/],
    ['instructions on attach', ['attach', 'Project-A', '/tmp', '--instructions', '/tmp'], null, /applies only to opencode and copilot/],
]) {
    test(`fails safely before any sandbox change: ${title}`, t => {
        const f = fixture(t);
        const empty = folder(f, 'EMPTY');
        const resolved = args.map(a => (a === 'EMPTY' ? empty : a));
        const result = f.run(resolved);
        assert.notEqual(result.status, 0);
        assert.match(result.stderr, message);
        assert.ok(!f.calls().some(c => ['create', 'run', 'mount', 'rm', 'exec', 'mcp'].includes(c[0])));
    });
}

test('a profile supplies instructions and mode', t => {
    const f = fixture(t);
    const src = folder(f, 'repo');
    write(path.join(src, 'AGENTS.md'), 'root\n');
    write(path.join(src, 'x', 'AGENTS.md'), 'x\n');
    write(path.join(f.dir, 'xdg', 'sbxw', 'profiles', 'rules.env'),
        `agent=opencode\ninstructions=${src}\ninstructions-mode=tree\n`);
    assert.equal(f.run(['--profile', 'rules', 'Project-A']).status, 0);
    assert.equal(fs.readFileSync(generated(f).file, 'utf8'), '<!-- AGENTS.md -->\nroot\n\n<!-- x/AGENTS.md -->\nx\n\n');
});

test('--save-profile stores the instructions folder as an absolute path', t => {
    const f = fixture(t);
    const src = folder(f, 'repo');
    write(path.join(src, 'AGENTS.md'), 'root\n');
    const result = f.run(['copilot', '--save-profile', 'rules', '--instructions', '../repo', '--instructions-mode', 'tree']);
    assert.equal(result.status, 0, result.stderr);
    assert.equal(fs.readFileSync(path.join(f.dir, 'xdg', 'sbxw', 'profiles', 'rules.env'), 'utf8'),
        `agent=copilot\nno-folder=false\ngitea=false\ninstructions=${src}\ninstructions-mode=tree\n`);
    assert.equal(f.calls().length, 0);
});

test('a profile with an invalid instructions mode is rejected', t => {
    const f = fixture(t);
    write(path.join(f.dir, 'xdg', 'sbxw', 'profiles', 'bad.env'), 'agent=opencode\ninstructions-mode=all\n');
    const result = f.run(['--profile', 'bad', 'Project-A']);
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /instructions-mode in .* must be file or tree/);
    assert.equal(f.calls().length, 0);
});

test('help describes --instructions and --instructions-mode', t => {
    const f = fixture(t);
    const result = f.run(['--help']);
    assert.equal(result.status, 0, result.stderr);
    for (const word of ['--instructions', '--instructions-mode', 'AGENTS.md']) {
        assert.ok(result.stdout.includes(word), `help should mention ${word}`);
    }
});
