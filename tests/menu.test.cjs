const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { fixture, root } = require('./support.cjs');

const lib = path.join(root, 'lib');
const sandboxCfgFile = (f, name) => path.join(f.dir, 'xdg', 'sbxw', 'sandboxes', `${name}.env`);
const openCodeConfig = f => {
    const arg = f.calls().filter(c => c[0] === 'run').at(-1).find(a => a.startsWith('OPENCODE_CONFIG_CONTENT='));
    return JSON.parse(arg.slice('OPENCODE_CONFIG_CONTENT='.length));
};
const openCodeCliConfig = f => {
    const arg = f.calls().filter(c => c[0] === 'run').at(-1).find(a => a.startsWith('OPENCODE_CLI_CONFIG_CONTENT='));
    return arg ? JSON.parse(arg.slice('OPENCODE_CLI_CONFIG_CONTENT='.length)) : null;
};

function runLib(f, body, keys = '', env = {}) {
    const prelude = [
        'set -Eeuo pipefail',
        `workspace="${f.workspace}"`,
        'for m in ui config sandbox_config names sbx gitea folders instructions profiles launch setup_ui wizard menu harness/registry; do',
        `  source "${lib}/$m.sh"`,
        'done',
        'load_config; apply_defaults; validate_settings; load_inventory; build_rows',
    ].join('\n');
    return spawnSync('/bin/bash', ['-c', `${prelude}\n${body}`], {
        input: keys, encoding: 'utf8', env: { ...f.env, ...env },
    });
}

test('instructions editor preloads a file, supports clearing, and cancels without saving', t => {
    const f = fixture(t);
    const src = path.join(f.dir, 'coding rules.txt');
    fs.writeFileSync(src, 'Rules.\n');
    const edit = `
        set_styles
        if configure_instructions_tui "$SOURCE_FILE"; then
            printf 'saved:<%s>' "$picked_instructions_path"
        else
            printf 'cancelled'
        fi`;
    const kept = runLib(f, edit, '\n', { SOURCE_FILE: src });
    assert.equal(kept.status, 0, kept.stderr);
    assert.equal(kept.stdout, `saved:<${src}>`);
    const cleared = runLib(f, edit, '\x01\x0b\n', { SOURCE_FILE: src });
    assert.equal(cleared.status, 0, cleared.stderr);
    assert.equal(cleared.stdout, 'saved:<>');
    const cancelled = runLib(f, edit, '\x1b', { SOURCE_FILE: src });
    assert.equal(cancelled.status, 0, cancelled.stderr);
    assert.equal(cancelled.stdout, 'cancelled');
});

test('path editing interprets arrows, delete, home, end and backspace rather than storing escapes', t => {
    const f = fixture(t);
    const result = runLib(f, `
        set_styles
        tui_edit_line "File path" "rules.tx"
        printf '%s' "$prompt_value"
    `, '\x1b[D\x1b[3~xt\x1b[H!\x1b[F\x7fT\n');
    assert.equal(result.status, 0, result.stderr);
    assert.equal(result.stdout, '!rules.txT');
    assert.ok(!result.stdout.includes('\x1b'));
});

test('invalid file input remains editable on retry', t => {
    const f = fixture(t);
    const src = path.join(f.dir, 'guide.txt');
    fs.writeFileSync(src, 'Rules.\n');
    const result = runLib(f, `
        set_styles
        configure_instructions_tui "$SOURCE_FILE.bad"
        printf '%s' "$picked_instructions_path"
    `, '\nz\x7f\x7f\x7f\x7f\n', { SOURCE_FILE: src });
    assert.equal(result.status, 0, result.stderr);
    assert.match(result.stderr, /must be a .md or .txt file/);
    assert.equal(result.stdout, src);
});

test('legacy sandbox tree settings can be edited and re-saved as a single file', t => {
    const f = fixture(t);
    const src = path.join(f.dir, 'rules.txt');
    fs.writeFileSync(src, 'Rules.\n');
    const file = sandboxCfgFile(f, 'project-a');
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, `instructions=${f.workspace}\ninstructions-mode=tree\n`);
    const result = runLib(f, `
        set_styles
        load_sandbox_config Project-A
        configure_instructions_tui "$sbx_cfg_instructions"
        sbx_cfg_instructions=$picked_instructions_path
        save_sandbox_config Project-A
    `, `\x01\x0b${src}\n`);
    assert.equal(result.status, 0, result.stderr);
    assert.match(result.stderr, /folder-tree instructions are no longer supported/);
    assert.equal(fs.readFileSync(file, 'utf8'), `instructions=${src}\n`);
});

test('global defaults set OpenCode default_agent and CLI theme/mode', t => {
    const f = fixture(t, {
        version: 'opencode v2.1.3',
        config: [
            'SBXW_OPENCODE_DEFAULT_AGENT=plan',
            'SBXW_OPENCODE_THEME=tokyonight',
            'SBXW_OPENCODE_THEME_MODE=dark',
            '',
        ].join('\n'),
    });
    const result = f.run(['opencode', 'Project-A']);
    assert.equal(result.status, 0, result.stderr);
    assert.equal(openCodeConfig(f).default_agent, 'plan');
    assert.deepEqual(openCodeCliConfig(f), { theme: { name: 'tokyonight', mode: 'dark' } });
});

test('per-sandbox locked settings apply to that sandbox without affecting others', t => {
    const f = fixture(t, {
        version: 'opencode v2.1.3',
        inventory: w => [
            { name: 'alpha', agent: 'opencode', workspaces: [w] },
            { name: 'beta', agent: 'opencode', workspaces: [w] },
        ],
    });
    const docs = path.join(f.dir, 'rules');
    fs.mkdirSync(docs, { recursive: true });
    fs.writeFileSync(path.join(docs, 'AGENTS.md'), 'Alpha rules.\n');

    fs.mkdirSync(path.dirname(sandboxCfgFile(f, 'alpha')), { recursive: true });
    fs.writeFileSync(sandboxCfgFile(f, 'alpha'), [
        'model=openrouter/openai/gpt-5',
        'default-agent=plan',
        'theme=catppuccin',
        'theme-mode=light',
        'mcp-servers=xcode',
        `instructions=${path.join(docs, 'AGENTS.md')}`,
        '',
    ].join('\n'));

    assert.equal(f.run(['opencode', 'alpha']).status, 0);
    const alphaCfg = openCodeConfig(f);
    assert.equal(alphaCfg.model, 'openrouter/openai/gpt-5');
    assert.equal(alphaCfg.default_agent, 'plan');
    assert.ok(alphaCfg.instructions && alphaCfg.instructions.length === 2);
    assert.deepEqual(openCodeCliConfig(f), { theme: { name: 'catppuccin', mode: 'light' } });
    const alphaMcps = f.calls().filter(c => c[0] === 'mcp').map(c => c[2]);
    assert.deepEqual(alphaMcps, ['xcode']);

    const beforeBeta = f.calls().length;
    assert.equal(f.run(['opencode', 'beta']).status, 0);
    const betaCfg = openCodeConfig(f);
    assert.equal(betaCfg.model, 'openrouter/anthropic/claude-haiku-5.5');
    assert.equal(betaCfg.default_agent, undefined);
    assert.equal(betaCfg.providers, undefined);
    assert.ok(betaCfg.instructions && betaCfg.instructions.length === 1);
    assert.equal(openCodeCliConfig(f), null);
    const betaMcps = f.calls().slice(beforeBeta).filter(c => c[0] === 'mcp').map(c => c[2]);
    assert.deepEqual(betaMcps, ['xcode', 'exa']);
});

test('mcp-servers=none on a sandbox skips all sbx mcp load calls', t => {
    const f = fixture(t, { version: 'opencode v2.1.3' });
    fs.mkdirSync(path.dirname(sandboxCfgFile(f, 'project-a')), { recursive: true });
    fs.writeFileSync(sandboxCfgFile(f, 'project-a'), 'mcp-servers=none\n');
    assert.equal(f.run(['opencode', 'Project-A']).status, 0);
    assert.equal(f.calls().filter(c => c[0] === 'mcp').length, 0);
});

test('Copilot per-sandbox locked tier and model apply to settings.json', t => {
    const f = fixture(t, { inventory: w => [{ name: 'cp', agent: 'copilot', workspaces: [w] }] });
    fs.mkdirSync(path.dirname(sandboxCfgFile(f, 'cp')), { recursive: true });
    fs.writeFileSync(sandboxCfgFile(f, 'cp'), 'model=gpt-5\ncopilot-tier=intelligence\n');
    assert.equal(f.run(['copilot', 'cp']).status, 0);
    assert.deepEqual(JSON.parse(fs.readFileSync(f.copilotSettings, 'utf8')), {
        model: 'gpt-5', autoTier: 'intelligence', theme: 'keep',
    });
});

test('creating a sandbox via CLI with --model locks it into the sandbox config', t => {
    const f = fixture(t, { inventory: () => [] });
    assert.equal(f.run(['opencode', 'Fresh', '--model', 'openrouter/openai/gpt-5']).status, 0);
    const saved = fs.readFileSync(sandboxCfgFile(f, 'fresh'), 'utf8');
    assert.match(saved, /model=openrouter\/openai\/gpt-5/);
});

test('an invalid sandbox config key aborts before launching the agent', t => {
    const f = fixture(t, { version: 'opencode v2.1.3' });
    fs.mkdirSync(path.dirname(sandboxCfgFile(f, 'project-a')), { recursive: true });
    fs.writeFileSync(sandboxCfgFile(f, 'project-a'), 'bogus=1\n');
    const result = f.run(['opencode', 'Project-A']);
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /Unknown sandbox setting/);
    assert.equal(f.calls().filter(c => c[0] === 'run').length, 0);
});

test('installer places sbxw directly in bin (no symlink, no nested sbxw/sbxw) and uninstalls cleanly', t => {
    const f = fixture(t, { inventory: w => [{ name: 'oc', agent: 'opencode', workspaces: [w] }] });
    const home = path.join(f.dir, 'home');
    const binDir = path.join(home, '.local', 'bin');
    const shareDir = path.join(home, '.local', 'share', 'sbxw');
    const env = { ...f.env, HOME: home };

    const inst = spawnSync('/bin/bash', [path.join(root, 'install.sh'), binDir], { env, encoding: 'utf8' });
    assert.equal(inst.status, 0, inst.stderr);

    const binPath = path.join(binDir, 'sbxw');
    assert.ok(fs.lstatSync(binPath).isFile() && !fs.lstatSync(binPath).isSymbolicLink(), 'sbxw is a regular file, not a symlink');
    assert.ok(!fs.existsSync(path.join(shareDir, 'sbxw')), 'no nested sbxw/sbxw');
    assert.ok(fs.existsSync(path.join(shareDir, 'menu.sh')), 'modules live directly in share/sbxw/');
    assert.ok(fs.existsSync(path.join(shareDir, 'harness', 'registry.sh')));

    const run = spawnSync(binPath, ['opencode', 'oc'], { cwd: f.workspace, env, encoding: 'utf8' });
    assert.equal(run.status, 0, run.stderr);

    const uninst = spawnSync('/bin/bash', [path.join(root, 'uninstall.sh'), binDir], { env, encoding: 'utf8' });
    assert.equal(uninst.status, 0, uninst.stderr);
    assert.ok(!fs.existsSync(binPath));
    assert.ok(!fs.existsSync(shareDir));
});

test('wizard shows agent-specific rows for OpenCode and Copilot', t => {
    const f = fixture(t);
    const oc = runLib(f, 'wiz_agent=opencode; wizard_build_rows; printf "%s\\n" "${wizard_rows[@]}"');
    assert.equal(oc.status, 0, oc.stderr);
    const ocRows = oc.stdout.trim().split('\n');
    assert.ok(ocRows.includes('default_agent'), 'OpenCode wizard includes default_agent');
    assert.ok(ocRows.includes('theme'), 'OpenCode wizard includes theme');
    assert.ok(ocRows.includes('instructions'), 'OpenCode wizard includes instructions');

    const cp = runLib(f, 'wiz_agent=copilot; wizard_build_rows; printf "%s\\n" "${wizard_rows[@]}"');
    assert.equal(cp.status, 0, cp.stderr);
    const cpRows = cp.stdout.trim().split('\n');
    assert.ok(!cpRows.includes('theme'), 'Copilot wizard hides OpenCode theme');
    assert.ok(cpRows.includes('copilot_tier'), 'Copilot wizard includes Auto tier');
    assert.ok(cpRows.includes('instructions'), 'Copilot wizard includes instructions');
});

test('browse_hub runs the highlighted sandbox on r, opens action sheet on Enter, and quits on q', t => {
    const f = fixture(t);
    const body = 'if browse_hub; then printf "RUN %s %s\\n" "$chosen_agent" "$chosen_name"; else printf "QUIT\\n"; fi';

    const fastRun = runLib(f, body, 'r');
    assert.equal(fastRun.status, 0, fastRun.stderr);
    assert.equal(fastRun.stdout.trim(), 'RUN opencode Project-A');

    // Enter opens action sheet (default item 0 is Run), second Enter confirms Run.
    const viaSheet = runLib(f, body, '\n\n');
    assert.equal(viaSheet.status, 0, viaSheet.stderr);
    assert.equal(viaSheet.stdout.trim(), 'RUN opencode Project-A');

    const quit = runLib(f, body, 'q');
    assert.equal(quit.status, 0, quit.stderr);
    assert.equal(quit.stdout.trim(), 'QUIT');
});

test('browse_hub works cleanly with zero sandboxes and quits on q', t => {
    const f = fixture(t, { inventory: () => [] });
    const body = 'if browse_hub; then printf "RUN\\n"; else printf "QUIT\\n"; fi';
    const res = runLib(f, body, 'q');
    assert.equal(res.status, 0, res.stderr);
    assert.equal(res.stdout.trim(), 'QUIT');
});

test('without a terminal, no arguments prints the usage and exits 2', t => {
    const f = fixture(t);
    const result = f.run([]);
    assert.equal(result.status, 2);
    assert.match(result.stderr, /Usage: sbxw ls/);
    assert.equal(f.calls().length, 0);
});
