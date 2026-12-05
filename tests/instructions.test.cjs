const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { fixture } = require('./support.cjs');

function write(file, text) {
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, text);
    return file;
}

const mounts = f => f.calls().filter(c => c[0] === 'mount');

function generated(f) {
    const mount = mounts(f).find(c => c[2].endsWith(':ro'));
    assert.ok(mount, 'a read-only instructions mount');
    const dir = mount[2].slice(0, -':ro'.length).split(':')[0];
    return {
        dir,
        file: path.join(dir, 'AGENTS.md'),
        sandboxFile: path.join(dir, 'sbxw-sandbox.instructions.md'),
    };
}

function openCodeConfig(f) {
    const run = f.calls().filter(c => c[0] === 'run').at(-1);
    const arg = run.find(a => a.startsWith('OPENCODE_CONFIG_CONTENT='));
    return JSON.parse(arg.slice('OPENCODE_CONFIG_CONTENT='.length));
}

for (const name of ['coding rules.md', 'style.txt', 'GUIDE.MD', 'RULES.TXT']) {
    test(`attaches ${name} as native OpenCode instructions without exposing its folder`, t => {
        const f = fixture(t);
        const src = write(path.join(f.dir, 'private guides', name), 'Be kind.\n');
        const result = f.run(['opencode', 'Project-A', '--instructions', src]);
        assert.equal(result.status, 0, result.stderr);
        const { dir, file, sandboxFile } = generated(f);
        assert.ok(dir.startsWith(path.join(f.dir, 'cache')));
        assert.equal(fs.readFileSync(file, 'utf8'), 'Be kind.\n');
        assert.deepEqual(openCodeConfig(f).instructions, [file, sandboxFile]);
        assert.match(fs.readFileSync(sandboxFile, 'utf8'), /inside a Docker Sandbox managed by SBXW/);
        assert.deepEqual(mounts(f).filter(c => c[2].includes(path.dirname(src))), []);
        assert.deepEqual(f.calls().filter(c => c[0] === 'umount').map(c => c[2]), [dir]);
        assert.deepEqual(f.record().attachments, []);
        assert.equal(fs.readFileSync(src, 'utf8'), 'Be kind.\n');
    });
}

test('each launch regenerates the copy from the current source, including empty files', t => {
    const f = fixture(t);
    const src = write(path.join(f.dir, 'rules.txt'), 'first\n');
    assert.equal(f.run(['opencode', 'Project-A', '--instructions', src]).status, 0);
    const { file } = generated(f);
    for (const text of ['second\n', '']) {
        write(src, text);
        assert.equal(f.run(['opencode', 'Project-A', '--instructions', src]).status, 0);
        assert.equal(fs.readFileSync(file, 'utf8'), text);
    }
});

test('Copilot receives the attached file and sandbox context as native instructions', t => {
    const f = fixture(t, { inventory: w => [{ name: 'cp', agent: 'copilot', workspaces: [w] }] });
    const src = write(path.join(f.dir, 'guide.txt'), 'Copilot rules.\n');
    const result = f.run(['copilot', 'cp', '--instructions', src]);
    assert.equal(result.status, 0, result.stderr);
    const { dir, file, sandboxFile } = generated(f);
    const exec = f.calls().filter(c => c[0] === 'exec' && c[1] === '-it').at(-1);
    const at = exec.indexOf(`COPILOT_CUSTOM_INSTRUCTIONS_DIRS=${dir}`);
    assert.ok(at > 0 && exec[at - 1] === '-e');
    assert.equal(fs.readFileSync(file, 'utf8'), 'Copilot rules.\n');
    assert.match(fs.readFileSync(sandboxFile, 'utf8'), /You may install project dependencies/);
});

test('without --instructions, the sandbox context is still mounted and configured', t => {
    const f = fixture(t);
    assert.equal(f.run(['opencode', 'Project-A']).status, 0);
    const { file, sandboxFile } = generated(f);
    assert.equal(mounts(f).length, 1);
    assert.ok(!fs.existsSync(file));
    assert.deepEqual(openCodeConfig(f).instructions, [sandboxFile]);
});

for (const [title, args, message] of [
    ['folder', ['opencode', 'Project-A', '--instructions', 'FOLDER'], /must be a .md or .txt file/],
    ['tree mode', ['opencode', 'Project-A', '--instructions-mode', 'tree'], /has been removed/],
    ['file mode', ['opencode', 'Project-A', '--instructions-mode', 'file'], /has been removed/],
    ['unsupported extension', ['opencode', 'Project-A', '--instructions', 'rules.json'], /must be a .md or .txt file/],
    ['colon', ['opencode', 'Project-A', '--instructions', 'a:b.md'], /cannot contain ':'/],
    ['newline', ['opencode', 'Project-A', '--instructions', 'a\nb.md'], /newlines/],
    ['missing file', ['opencode', 'Project-A', '--instructions', '/no/such/file.md'], /Not a readable instructions file/],
    ['instructions on attach', ['attach', 'Project-A', '/tmp', '--instructions', '/tmp'], /applies only to opencode and copilot/],
]) {
    test(`fails safely before any sandbox change: ${title}`, t => {
        const f = fixture(t);
        const result = f.run(args.map(a => a === 'FOLDER' ? f.workspace : a));
        assert.notEqual(result.status, 0);
        assert.match(result.stderr, message);
        assert.ok(!f.calls().some(c => ['create', 'run', 'mount', 'rm', 'exec', 'mcp'].includes(c[0])));
    });
}

test('a profile supplies a file and newly saved profiles omit instructions-mode', t => {
    const f = fixture(t);
    const src = write(path.join(f.dir, 'rules.md'), 'root\n');
    const result = f.run(['opencode', '--save-profile', 'rules', '--instructions', '../rules.md']);
    assert.equal(result.status, 0, result.stderr);
    assert.equal(fs.readFileSync(path.join(f.dir, 'xdg', 'sbxw', 'profiles', 'rules.env'), 'utf8'),
        `agent=opencode\nno-folder=false\ngitea=false\ninstructions=${src}\n`);
    assert.equal(f.calls().length, 0);
    assert.equal(f.run(['--profile', 'rules', 'Project-A']).status, 0);
    assert.equal(fs.readFileSync(generated(f).file, 'utf8'), 'root\n');
});

test('legacy single-folder profiles migrate explicitly without accepting new folder input', t => {
    const f = fixture(t);
    const src = write(path.join(f.dir, 'guide', 'AGENTS.md'), 'legacy\n');
    write(path.join(f.dir, 'xdg', 'sbxw', 'profiles', 'rules.env'),
        `agent=opencode\ninstructions=${path.dirname(src)}\ninstructions-mode=file\n`);
    const result = f.run(['--profile', 'rules', 'Project-A']);
    assert.equal(result.status, 0, result.stderr);
    assert.match(result.stderr, /legacy instructions/);
    assert.equal(fs.readFileSync(generated(f).file, 'utf8'), 'legacy\n');
});

test('legacy trees are not silently reduced to their root AGENTS.md', t => {
    const f = fixture(t);
    const src = write(path.join(f.dir, 'guide', 'AGENTS.md'), 'root\n');
    write(path.join(f.dir, 'xdg', 'sbxw', 'profiles', 'rules.env'),
        `agent=opencode\ninstructions=${path.dirname(src)}\ninstructions-mode=tree\n`);
    const result = f.run(['--profile', 'rules', 'Project-A']);
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /folder-tree instructions are no longer supported/);
    assert.equal(mounts(f).length, 0);
});

test('a created sandbox remembers the absolute instructions file on subsequent launches', t => {
    const f = fixture(t, { inventory: () => [] });
    const src = write(path.join(f.dir, 'guide.md'), 'saved\n');
    const result = f.run(['opencode', 'fresh', '--instructions', '../guide.md']);
    assert.equal(result.status, 0, result.stderr);
    assert.equal(fs.readFileSync(path.join(f.dir, 'xdg', 'sbxw', 'sandboxes', 'fresh.env'), 'utf8'),
        `instructions=${src}\n`);
    fs.writeFileSync(f.env.INVENTORY_FILE, JSON.stringify([
        { name: 'fresh', agent: 'opencode', workspaces: [f.workspace] },
    ]));
    write(src, 'updated saved instructions\n');
    assert.equal(f.run(['opencode', 'fresh']).status, 0);
    assert.equal(fs.readFileSync(generated(f).file, 'utf8'), 'updated saved instructions\n');
});

test('Copilot gets sandbox context without creating a conflicting AGENTS.md', t => {
    const f = fixture(t, { inventory: w => [{ name: 'cp', agent: 'copilot', workspaces: [w] }] });
    const result = f.run(['copilot', 'cp']);
    assert.equal(result.status, 0, result.stderr);
    const { dir, file, sandboxFile } = generated(f);
    assert.ok(!fs.existsSync(file));
    assert.ok(fs.existsSync(sandboxFile));
    const exec = f.calls().filter(c => c[0] === 'exec' && c[1] === '-it').at(-1);
    assert.ok(exec.includes(`COPILOT_CUSTOM_INSTRUCTIONS_DIRS=${dir}`));
});

test('project AGENTS.md and the attached source remain unchanged', t => {
    const f = fixture(t);
    const projectFile = write(path.join(f.workspace, 'AGENTS.md'), 'Project instructions.\n');
    const attachedFile = write(path.join(f.dir, 'attached.md'), 'Attached instructions.\n');
    const result = f.run(['opencode', 'Project-A', '--instructions', attachedFile]);
    assert.equal(result.status, 0, result.stderr);
    const { file } = generated(f);
    assert.equal(fs.readFileSync(projectFile, 'utf8'), 'Project instructions.\n');
    assert.equal(fs.readFileSync(attachedFile, 'utf8'), 'Attached instructions.\n');
    assert.equal(fs.readFileSync(file, 'utf8'), 'Attached instructions.\n');
});

test('help describes one instructions file, not folder modes', t => {
    const result = fixture(t).run(['--help']);
    assert.equal(result.status, 0, result.stderr);
    assert.match(result.stdout, /--instructions FILE/);
    assert.match(result.stdout, /\.md or .txt file/);
    assert.ok(!result.stdout.includes('--instructions-mode'));
});
