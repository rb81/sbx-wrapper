const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { spawnSync } = require('node:child_process');

const root = path.resolve(__dirname, '..');
const script = path.join(root, 'sbxw');
const openRouterPolicies = [
    { action: 'provider.use', resource: '*', effect: 'deny' },
    { action: 'provider.use', resource: 'openrouter', effect: 'allow' },
];
const openCodeConfigBase = {
    model: 'openrouter/anthropic/claude-haiku-5.5',
    policies: openRouterPolicies,
};
const sandboxInstructionsKey = crypto.createHash('sha256')
    .update('sbxw-sandbox-context-v1').digest('hex').slice(0, 16);
const openCodeConfig = f => ({
    ...openCodeConfigBase,
    instructions: [path.join(
        f.env.XDG_CACHE_HOME,
        'sbxw',
        'instructions',
        sandboxInstructionsKey,
        'sbxw-sandbox.instructions.md',
    )],
});

function fixture(t, options = {}) {
    assert.ok(process.env.TMPDIR, 'TMPDIR must be set');
    const dir = fs.mkdtempSync(path.join(process.env.TMPDIR, 'sbxw-test-'));
    t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
    const bin = path.join(dir, 'bin');
    let workspace = path.join(dir, 'Project Folder');
    fs.mkdirSync(bin);
    fs.mkdirSync(workspace);
    workspace = fs.realpathSync(workspace);
    const log = path.join(dir, 'calls.jsonl');
    const envLog = path.join(dir, 'env.jsonl');
    const upgrades = path.join(dir, 'upgrades.jsonl');
    const version = path.join(dir, 'version');
    fs.writeFileSync(version, options.version || '1.10.0');
    fs.writeFileSync(path.join(bin, 'sbx'), `#!${process.execPath}
const fs = require('node:fs');
const { spawnSync } = require('node:child_process');
const args = process.argv.slice(2);
fs.appendFileSync(process.env.CALL_LOG, JSON.stringify(args) + '\\n');
fs.appendFileSync(process.env.ENV_LOG, JSON.stringify({ args, herdr: process.env.HERDR_AGENT || null }) + '\\n');
if (args[0] === process.env.FAIL_COMMAND ||
    (args[0] === 'mcp' && args[2] === process.env.FAIL_MCP)) {
    console.error('mock sbx failure');
    process.exit(17);
}
if (args[0] === 'ls') process.stdout.write(fs.readFileSync(process.env.INVENTORY_FILE, 'utf8'));
if (args[0] === 'rm') {
    const names = args.slice(1).filter(a => !a.startsWith('-'));
    const kept = JSON.parse(fs.readFileSync(process.env.INVENTORY_FILE, 'utf8'))
        .filter(s => !names.includes(s.name));
    fs.writeFileSync(process.env.INVENTORY_FILE, JSON.stringify(kept));
}
if (args[0] === 'inspect') process.stdout.write(process.env.INSPECT);
if (args[0] === 'secret') process.stdout.write(process.env.SECRETS);
if (args[0] === 'exec') {
    let rest = args.slice(1);
    let cwd = process.cwd();
    while (rest[0] && rest[0].startsWith('-')) {
        if (rest[0] === '-w') cwd = rest[1];
        rest = rest.slice(['-u', '-w', '-e'].includes(rest[0]) ? 2 : 1);
    }
    const commandArgs = rest.slice(2).map(a => a.split('/etc/sbxw').join(process.env.ETC_DIR));
    const readingRecord = commandArgs.includes('__SBXW_RECORD_BEGIN__');
    if (readingRecord && process.env.RECORD_FIRST_BAD === '1' &&
        !fs.existsSync(process.env.ETC_DIR + '.read-once')) {
        fs.writeFileSync(process.env.ETC_DIR + '.read-once', '');
        console.log('__SBXW_RECORD_BEGIN__\\n{partial\\n__SBXW_RECORD_END__');
        process.exit(0);
    }
    if (readingRecord && process.env.RECORD_PREFIX) console.log(process.env.RECORD_PREFIX);
    const result = spawnSync(rest[1], commandArgs, { stdio: 'inherit', cwd });
    if (readingRecord && process.env.RECORD_SUFFIX) console.log(process.env.RECORD_SUFFIX);
    process.exit(result.status ?? 1);
}
if (args[0] === 'run') {
    if (args.includes('--no-remote')) {
        console.error('error: --no-remote was removed');
        process.exit(1);
    }
    process.exit(Number(process.env.AGENT_STATUS || 0));
}
`, { mode: 0o755 });
    const etcDir = path.join(dir, 'etc-sbxw');
    const copilotHome = path.join(dir, 'copilot-home');
    const copilotSettings = path.join(copilotHome, 'settings.json');
    fs.mkdirSync(copilotHome);
    if (options.copilotSettings !== undefined) {
        fs.writeFileSync(copilotSettings, options.copilotSettings);
    } else {
        fs.writeFileSync(copilotSettings, JSON.stringify({
            model: 'old-model', autoTier: 'intelligence', theme: 'keep',
        }));
    }
    fs.writeFileSync(path.join(bin, 'copilot'), `#!${process.execPath}
const fs = require('node:fs');
const args = process.argv.slice(2);
if (args[0] === 'update') process.exit(Number(process.env.UPDATE_STATUS || 0));
if (args[0] === '--help') {
    console.log(process.env.COPILOT_HELP);
    process.exit(0);
}
if (args[0] === '--version') {
    console.log('GitHub Copilot CLI 1.0.107.');
    process.exit(0);
}
fs.appendFileSync(process.env.AGENT_LOG, JSON.stringify({
    args, cwd: process.cwd(),
}) + '\\n');
process.exit(Number(process.env.AGENT_STATUS || 0));
`, { mode: 0o755 });
    const agentLog = path.join(dir, 'agent.jsonl');
    fs.writeFileSync(path.join(bin, 'opencode'), `#!${process.execPath}
const fs = require('node:fs');
const args = process.argv.slice(2);
if (args[0] === '--version') {
    console.log(fs.readFileSync(process.env.VERSION_FILE, 'utf8'));
} else {
    fs.appendFileSync(process.env.UPGRADE_LOG, JSON.stringify(args) + '\\n');
    if (process.env.FAIL_UPGRADE === '1') process.exit(19);
    if (args.includes('--major') && process.env.STUCK_V1 !== '1')
        fs.writeFileSync(process.env.VERSION_FILE, 'opencode v2.1.3');
}
`, { mode: 0o755 });
    const inventory = options.inventory
        ? options.inventory(workspace)
        : [{ name: 'Project-A', agent: 'opencode', workspaces: [workspace] }];
    const inventoryFile = path.join(dir, 'inventory.json');
    fs.writeFileSync(inventoryFile, JSON.stringify(inventory));
    const configFile = path.join(dir, 'sbxw.conf');
    if (options.config !== undefined) fs.writeFileSync(configFile, options.config);
    const inherited = { ...process.env };
    for (const key of Object.keys(inherited)) {
        if (key.startsWith('SBXW_') || key === 'GITEA_HOST') delete inherited[key];
    }
    const env = {
        ...inherited,
        SBXW_CONFIG: configFile,
        XDG_CONFIG_HOME: path.join(dir, 'xdg'),
        XDG_CACHE_HOME: path.join(dir, 'cache'),
        PATH: `${bin}:${process.env.PATH}`,
        CALL_LOG: log,
        ENV_LOG: envLog,
        UPGRADE_LOG: upgrades,
        VERSION_FILE: version,
        INVENTORY_FILE: inventoryFile,
        INSPECT: '{"kits":[]}',
        SECRETS: 'gitea\n',
        FAIL_COMMAND: '',
        FAIL_MCP: '',
        FAIL_UPGRADE: '',
        STUCK_V1: '',
        AGENT_STATUS: '',
        COPILOT_HOME: copilotHome,
        AGENT_LOG: agentLog,
        UPDATE_STATUS: '',
        COPILOT_HELP: 'Options:\n      --sync-session[=<on|off>]',
        ETC_DIR: etcDir,
        RECORD_FIRST_BAD: '',
        RECORD_PREFIX: '',
        RECORD_SUFFIX: '',
        SBX_XCODE_MCP: 'xcode',
        SBX_EXA_MCP: 'exa',
        ...options.env,
    };
    const readLog = file => fs.existsSync(file)
        ? fs.readFileSync(file, 'utf8').trim().split('\n').filter(Boolean).map(JSON.parse)
        : [];
    const recordFile = path.join(etcDir, 'attachments.json');
    return {
        dir, bin, workspace, env, copilotSettings, recordFile,
        run(args = [], input = '') {
            return spawnSync('/bin/bash', [script, ...args], {
                cwd: workspace, env, input, encoding: 'utf8',
            });
        },
        calls: () => readLog(log),
        sbxEnv: () => readLog(envLog),
        agentRuns: () => readLog(agentLog),
        upgrades: () => readLog(upgrades),
        record: () => fs.existsSync(recordFile)
            ? JSON.parse(fs.readFileSync(recordFile, 'utf8'))
            : null,
        seedRecord: value => {
            fs.mkdirSync(etcDir, { recursive: true });
            fs.writeFileSync(recordFile, JSON.stringify(value));
        },
    };
}

module.exports = { fixture, root, script, openCodeConfig, openRouterPolicies };
