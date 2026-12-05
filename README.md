# sbxw

One Bash script for running OpenCode or Copilot in Docker Sandboxes.
Requires macOS Bash, `jq`, and the standalone Docker Sandboxes CLI
(`sbx`, tested with v0.51.0, authenticated and running). The `xcode` and `exa`
MCP servers must already be registered with `sbx mcp add`.

## Install

```bash
bash install.sh
```

Installs `sbxw` directly in `~/.local/bin/sbxw` (no symlinks) and copies its
helper modules into `~/.local/share/sbxw/`. Also removes the old `sbx-opencode`
and `sbx-copilot` commands from that directory. Add the bin directory to your
shell's `PATH` if necessary. To choose a different directory:

```bash
bash install.sh /your/bin
```

The helper modules go into `share/sbxw` next to the bin directory's parent, so
`/your/bin` gets `<parent>/share/sbxw/`. No package dependencies are installed.
Re-run the installer after changing the script. You can also run without
installing: `bash sbxw --help`.

## Uninstall

```bash
bash uninstall.sh
```

Removes `sbxw` and its library (and any leftover `sbx-opencode` or
`sbx-copilot`) from `~/.local/bin` and `~/.local/share/sbxw`. For a custom
directory, use `bash uninstall.sh /your/bin`.
Safe to run again. Leaves the directory, shell `PATH`, Docker sandboxes, MCP
registrations, and configuration unchanged.

## Commands

### The interactive menu (`sbxw` and `sbxw ls`)

In a terminal, running `sbxw` (or `sbxw ls`) opens one unified menu for
everything — no need to switch back and forth between `sbx` and `sbxw`:

- **Sandboxes list**: shows every sandbox with its live status (`●` running,
  `○` stopped), agent, last use, primary folder, Gitea state, and any locked
  settings. Select a sandbox and press **Enter** to choose **Run**, **Edit
  settings**, **Manage folders**, or **Delete** (or press **r**, **e**, or
  **d** directly).
- **+ New sandbox** (or **n**): guided creation wizard. Choose OpenCode or
  Copilot, name, primary folder (or mountless), Gitea kit, model, OpenCode
  default agent & theme, Copilot Auto tier, read-only `.md` or `.txt` instructions
  source, and MCP servers. Every chosen setting is locked onto that sandbox on
  creation.
- **Settings & Setup** (or **s**):
  - **Global defaults**: edit `~/.config/sbxw/config` with live hints and
    validation (models, providers, OpenCode default agent & theme, Copilot
    tier, default MCPs, Gitea host).
  - **Secrets & Gitea**: list stored secrets (`sbx secret ls`), run a guided
    Gitea setup (sets `GITEA_HOST` and stores either the standard `gitea` kit
    secret or a custom `sbx secret set-custom` host secret), add/update service
    or custom secrets, import from environment, or remove secrets. Secret
    values are entered directly into `sbx` and never stored by `sbxw`.
  - **MCP servers**: view status (`sbx mcp ls`), pick default MCP servers,
    register remote (`--url`) or local (`--command`) servers, authorize OAuth
    (`sbx mcp auth`), inspect, or remove servers.

| Key | Action |
| --- | --- |
| **Up/Down** or `k`/`j` | Move the selection (wraps around) |
| **PgUp/PgDn**, **Home/End** | Jump a page, or to the first or last item |
| **/** | Filter sandboxes by name, agent or folder (**Enter** keeps, **Esc** clears) |
| **Enter** | Open sandbox actions (Run / Edit / Folders / Delete), or activate menu item |
| **r** | Run the highlighted sandbox immediately |
| **e** | Edit the highlighted sandbox's locked settings |
| **n** | Open the New sandbox wizard |
| **s** | Open Settings & Setup (defaults, secrets, Gitea, MCPs) |
| **d** | Delete the highlighted sandbox (see below) |
| **q** or **Esc** | Back / quit |

**Per-sandbox locked settings.** Settings configured for a sandbox are saved in
`~/.config/sbxw/sandboxes/NAME.env` (plain `KEY=value` data, never sourced, no
secrets). Agent, primary folder, and Gitea kit are locked by Docker Sandboxes
at creation and require recreating the sandbox to change. Everything else —
model, OpenCode default agent and theme, Copilot Auto tier, MCP servers,
read-only instructions files, and attached folders — can be changed
anytime in **Edit settings**. Deleting a sandbox also removes its saved
settings file.

**Deleting.** Press **d**, then **y** to confirm. Any other key cancels. The
deletion runs `sbx rm --force`, so it also stops a running sandbox. Its host
folder is kept. A sandbox created with `--no-folder` has no host folder, and
its files are lost, so after **y** you must type the sandbox's name and press
Enter. Deleting also removes the sandbox's own secrets, as `sbx rm` does.

Without an interactive terminal, `sbxw` prints usage and exits with status 2, and
`sbxw ls` prints the plain sandbox table and exits 0.

```bash
sbxw                              # in a terminal: open the unified sbxw menu
sbxw ls                          # same menu in a terminal; plain list when piped
sbxw opencode assistant          # open or create "assistant" (OpenCode)
sbxw copilot assistant           # open or create "assistant" (Copilot)
sbxw opencode                    # reopen this folder's sandbox, or ask for a name
sbxw opencode --new              # another sandbox for this folder: project-folder-2
sbxw opencode scratch --no-folder  # create "scratch" with no folder attached
sbxw opencode work --gitea       # create "work" with Gitea access (see below)
sbxw copilot assistant -- --resume # pass arguments to the agent after --
sbxw opencode assistant --attach ~/docs  # also attach ~/docs for this launch
sbxw opencode docs --instructions ~/rules.md  # read-only native instructions
sbxw opencode assistant --model openrouter/openai/gpt-5  # model for this launch
sbxw --profile work project-a    # launch with a saved profile
sbxw attach assistant ~/shared --ro      # attach a folder to an existing sandbox
sbxw detach assistant ~/shared           # detach it again
sbxw folders assistant                   # list the primary and attached folders
sbxw --help                      # full help
```

### `sbxw opencode NAME` and `sbxw copilot NAME`

- If a sandbox named `NAME` exists, it opens as it is, and the sandbox must
  belong to the same agent. If the current folder is not attached to it, you
  are asked whether to attach it: `n` (default) skips it, `o` attaches it for
  this session only, and `a` attaches it until you detach it. The prompt
  appears only in an interactive terminal.
- If it does not exist, it is created for the current folder, then opened.
  `--no-folder` creates it without a host folder instead.
- Names are normalized: `"Project A"` becomes `project-a`. Existing names
  match exactly first, then by normalized lowercase name. Names are unique
  across agents, and must be at least two letters or numbers. `default` is
  reserved.
- With no `NAME`, `sbxw` reopens the most recently used sandbox of this agent
  whose primary folder is the current folder. If there is none, you are
  prompted. The suggested name is the current folder's name, and Enter accepts
  it. A name that already exists is rejected and you are asked again.
- Only one name is allowed. Arguments after `--` go to the agent unchanged.

### `--new`

Creates another sandbox for the same folder instead of reopening the one that
exists. The name gets a numeric suffix when the name is taken:

```bash
sbxw opencode --new          # project-folder, then project-folder-2, -3, ...
sbxw copilot Dev --new       # dev, or dev-2 if dev exists
```

### `--no-folder`

Creates a sandbox with no host folder (`sbx create --name NAME AGENT`). The
agent starts in the template's working directory, and files there are deleted
when the sandbox is removed. Use `sbx cp` to move files in or out. It has no
effect on a sandbox that already exists. It never reopens a sandbox from the
current folder.

### `--model`

Uses another model for one launch: `sbxw opencode NAME --model MODEL` sets
`SBXW_OPENCODE_MODEL`, and `sbxw copilot NAME --model MODEL` sets
`SBXW_COPILOT_MODEL`. It takes the same characters as the settings.

### Profiles

A profile saves launch options under a name, so you can start the same setup
again:

```bash
sbxw opencode --save-profile work --gitea --model openrouter/openai/gpt-5
sbxw --profile work project-a            # open or create project-a with those options
sbxw --profile work --no-folder scratch  # command-line flags add to the profile
```

- Profiles are `~/.config/sbxw/profiles/NAME.env` (or under
  `$XDG_CONFIG_HOME/sbxw/profiles`), one `KEY=value` per line. Keys are `agent`
  (`opencode` or `copilot`), `no-folder`, `gitea` (`true` or `false`), `model`,
  `instructions` (a `.md` or `.txt` file path). Unknown keys are rejected.
- Profiles are read, never run, and hold no secrets, scripts, or network rules.
- `--save-profile` writes the options from the command and exits. It creates or
  changes no sandbox, and a profile does not store a sandbox name.
- A command-line `--model` overrides the profile's model. `--gitea` and
  `--no-folder` can add to a profile, but cannot switch off a flag it sets.

### herdr

With `SBXW_HERDR=1` in the settings file (or set in Settings & Setup), the sbx
command that starts the agent runs with `HERDR_AGENT` set to the agent's name.
The variable is set on that command only. Other commands are unchanged, and
launches outside herdr load as normal.

### `--gitea`

Creates the sandbox with the [Gitea kit](https://docs.docker.com/ai/sandboxes/customize/kits),
`docker.io/sbx/gitea:latest`. The kit gives the agent git over HTTPS, the
Gitea API, and the `tea` CLI against your Gitea instance. The token stays on
the host: the sandbox only sees a placeholder, and the proxy adds the real
token to requests for your Gitea host.

One-time setup:

```bash
sbx secret set gitea        # token with write:repository (add write:issue for issues and PRs)
```

`sbxw` needs the Gitea host, such as `git.example.com` or `git.example.com:3000`.
It reads `GITEA_HOST` from the environment first, then from the config file. If
neither has it, `sbxw` asks for it and saves it to the config file, with a
message saying where.

- `--gitea` applies only when a sandbox is created. It is opt-in: setting
  `GITEA_HOST` by itself changes nothing.
- The host is fixed at creation. To change it, or to add Gitea to a sandbox
  that was created without it, run `sbx rm NAME` and create the sandbox again.
  `sbxw` refuses `--gitea` on an existing sandbox that does not have the kit,
  and does not delete anything itself.
- Before creating the sandbox, `sbxw` stops if no Gitea token is stored, so
  nothing is created without one.
- The first time, `sbx` may ask you to approve the Gitea host for the sandbox.
- Gitea sandboxes show `Gitea: on` in the `sbxw ls` details line.

### Agent arguments

Everything after `--` is passed to the agent. For example, `-- --continue`
continues the last OpenCode session, and `-- --resume` resumes the last
Copilot conversation. The wrapper does not interpret these arguments.

### Attaching folders

Folders can be attached to a sandbox after it was created. They are mounted
with `sbx mount`, so the agent sees them at the same path as on your Mac.

- **Read-write by default.** Add `--ro` for read-only. Writes to a read-only
  folder fail inside the sandbox.
- **Always or once.** `attach` keeps a folder until you run `detach`. With
  `opencode` or `copilot`, `--attach PATH --once` keeps it only for that
  session: it is detached when the agent exits, including after an error.
- **Launch options.** `--attach PATH` (repeatable) attaches before the agent
  starts. `--ro` and `--once` apply to every `--attach` folder in the same
  command.
- **Existing folders.** Attaching a folder that is already attached does not
  change it. Detach it first to change its mode or lifetime.
- **Primary folder.** The folder a sandbox was created with cannot be attached
  again or detached. `sbxw folders NAME` shows it.
- **Stopped sandboxes.** `attach`, `detach`, and `folders` start a stopped
  sandbox first, because `sbx mount` works only on a running sandbox.
- **Record.** Attached folders are listed in `/etc/sbxw/attachments.json`
  inside the sandbox. Only root can change it, and the wrapper writes it as
  root. Removing the sandbox removes the record.
- **Leftovers.** If a `--once` folder was not detached (for example, after a
  crash), the next launch detaches it before the agent starts. Do not run two
  sessions on the same sandbox at once if one of them uses `--once`: the first
  session to exit detaches the other's folder.
- **Support.** `sbx mount` and `sbx umount` are not in Docker's public
  documentation. They were tested with `sbx` v0.50.1 on macOS. Check
  `sbx mount --help` after upgrading `sbx`.
- **Limit.** `sbxw ls` shows only the primary folder. Use `sbxw folders NAME`
  to see attached folders, because listing them requires starting the sandbox.

### Read-only instructions

Attach any Markdown or text file as native agent instructions, read-only:

```bash
sbxw opencode docs --instructions ~/Notes/rules.md
sbxw copilot docs --instructions ~/Notes/coding-style.txt
```

- Select one `.md` or `.txt` file; it does not need to be named `AGENTS.md`.
  Folder and tree modes, including `--instructions-mode`, have been removed.
- The Instructions field is prefilled and editable with arrow keys, Home/End,
  Backspace and Delete. Clear it to remove the optional attached file; SBXW's
  sandbox context remains enabled. Esc cancels.
- Each launch copies the optional attached file to a generated `AGENTS.md` and
  writes SBXW's environment note as a separate
  `sbxw-sandbox.instructions.md` in `~/.cache/sbxw/instructions/<hash>/` (or
  under `$XDG_CACHE_HOME`). It mounts that folder read-only without changing
  the project's own `AGENTS.md` or the attached source. The mount is removed
  when the agent exits.
- OpenCode receives both files as separate entries in its `instructions` list.
  Copilot gets the folder in `COPILOT_CUSTOM_INSTRUCTIONS_DIRS`; its own
  project-level instructions are left in place. Copilot reads instructions at
  session start, so changes apply to the next session.
- Profiles and per-sandbox settings store `instructions=` as an absolute file
  path. Legacy single-folder settings still use that folder's `AGENTS.md`,
  with a migration warning. Re-save them to store the file path. Legacy tree
  settings require selecting one file; files are never silently combined.

### Startup errors and repeated network prompts

The attachment record is `/etc/sbxw/attachments.json` inside each sandbox.
Startup messages from `sbx exec` are separated from the JSON payload. An
invalid payload is retried once without changing the file. If it is still
invalid, launch stops and reports an inspection command; the record is never
automatically deleted or reset, since that could lose track of mounted folders.

The Open/Balanced/Locked Down prompt comes from Docker Sandboxes, not from
OpenCode or Copilot. It appears when `sbx` has no global network preset.
`sbxw` does not reset or select policies. If the prompt returns after an update,
inspect `sbx policy ls` and `sbx --version`. Only if no preset is set, initialise
your chosen preset with `sbx policy init balanced`, `sbx policy init allow-all`
(Open), or `sbx policy init deny-all` (Locked Down). Do not use
`sbx policy reset` as a repair: it deletes custom rules and stops sandboxes.
See Docker's [network preset guidance](https://docs.docker.com/ai/governance/local/network-rules/#set-or-reset-the-preset).

## Settings

Settings come from `~/.config/sbxw/config`, or from the file named by
`SBXW_CONFIG`. Environment variables override the file. Each line is
`KEY=value`. Blank lines and lines starting with `#` are ignored. Unknown keys
and malformed lines stop the launch before any sandbox is touched. An empty
value uses the default.

```bash
# ~/.config/sbxw/config
SBXW_OPENCODE_MODEL=openrouter/anthropic/claude-haiku-5.5
SBXW_OPENCODE_PROVIDERS=openrouter
SBXW_MCP_SERVERS=xcode exa
SBXW_COPILOT_MODEL=auto
SBXW_COPILOT_TIER=balance
GITEA_HOST=git.example.com
```

| Setting | Default | Meaning |
| --- | --- | --- |
| `SBXW_OPENCODE_MODEL` | `openrouter/anthropic/claude-haiku-5.5` | Default model for new OpenCode sessions. |
| `SBXW_OPENCODE_PROVIDERS` | `openrouter` | Providers OpenCode may use, space separated. Other providers are denied. |
| `SBXW_OPENCODE_DEFAULT_AGENT` | none | Default OpenCode primary agent (for example `build` or `plan`). |
| `SBXW_OPENCODE_THEME` | none | OpenCode TUI theme name via `OPENCODE_CLI_CONFIG_CONTENT` (for example `tokyonight`). |
| `SBXW_OPENCODE_THEME_MODE` | none | OpenCode TUI color mode: `system`, `dark`, or `light`. |
| `SBXW_MCP_SERVERS` | `xcode exa` | MCP servers loaded on every launch, space separated (or `none`). Each must be registered with `sbx mcp add`. |
| `SBXW_COPILOT_MODEL` | `auto` | Default Copilot model. |
| `SBXW_COPILOT_TIER` | `balance` | Copilot Auto tier: `efficiency`, `balance`, or `intelligence`. |
| `SBXW_HERDR` | `0` | Set to `1` to run each agent launch with `HERDR_AGENT` set, so herdr can detect it. See [herdr](#herdr). |
| `GITEA_HOST` | none | Gitea host for `--gitea`, such as `git.example.com`. Unlike the others, it has no default and is not `SBXW_`-prefixed. The environment variable is read first, then this file. If neither has it, `sbxw` asks once and saves it here. |

`SBX_XCODE_MCP` and `SBX_EXA_MCP` still set the default server names when
`SBXW_MCP_SERVERS` is not set.

## Launch behavior

- Every launch loads each server in `SBXW_MCP_SERVERS` with `sbx mcp load`,
  reads the folder record and starts the sandbox if needed, detaches leftover
  `--once` folders, attaches any `--attach` folders, then starts the agent
  (`sbx run --name` for OpenCode, `sbx exec -it` for Copilot). Errors stop the
  launch rather than skipping MCP servers, updates, or folder changes.
- OpenCode runs `opencode upgrade` on every launch. If still on V1, it then
  runs `opencode upgrade --major` and verifies V2 before starting the agent.
  Updating needs network access allowed by your sandbox policies. If the
  update fails but OpenCode is already on V2, the launch continues with a
  warning, so an offline launch still works. A failed migration from V1 stops
  the launch.
  **V2 changes plugin and server APIs**; the wrapper does not rewrite your
  configuration or port plugins. Back up custom V1 configuration beforehand.
- OpenCode launches with `OPENCODE_DISABLE_FREE_MODELS=1` to hide its free
  models. It also receives inline V2 `provider.use` policies that deny all
  providers except those in `SBXW_OPENCODE_PROVIDERS` (default `openrouter`).
  Anthropic and OpenAI models offered **through OpenRouter** remain available.
  Configure your OpenRouter credential with `sbx secret set openrouter`. These
  are launch-time settings, not edits to your config files. Higher-authority system or Console policies still take
  precedence. Use a fresh OpenCode server session for the settings to apply.
- OpenCode's default for new sessions is **Claude Haiku 5.5 via OpenRouter**
  (`openrouter/anthropic/claude-haiku-5.5`). A resumed session's existing
  model selection takes precedence.
- Before launching Copilot, the wrapper runs `copilot update` in the sandbox,
  like the OpenCode upgrade. If the update fails, the launch continues with the
  installed version. The launch stops if the installed Copilot does not list
  `--sync-session`, because sync cannot be turned off without it.
- Before launching Copilot, the wrapper sets `model` and `autoTier` in the
  sandbox's `~/.copilot/settings.json` (or `$COPILOT_HOME/settings.json`) with
  `jq` inside the sandbox. This saves **Auto Balance** as the default for
  new conversations while preserving unrelated settings. A missing file is
  created. A file that cannot be parsed (for example, one with comments) aborts
  the launch and is left unchanged. Repository settings, explicit agent
  arguments, and resumed session selections may override the defaults. These
  saved settings remain after uninstalling.
- Copilot runs as `copilot --yolo --sync-session=off` through `sbx exec -it` in
  the primary folder. `--sync-session=off` disables read-only account history
  sync for this run. The sbx Copilot launcher rejects `--sync-session` when it
  is passed through `sbx run`, so `exec` is used instead. Copilot 1.0.103
  removed `--remote` and `--no-remote`, and the wrapper rejects them. Explicit
  `--connect`, `--host-environment`, `--host-ahp`, and sync overrides are also
  rejected. Incoming connections are a separate control: use `/remote off` in a
  session and manage registered environments in `/environments`.
- No registry, background process, host credentials, or Docker settings are
  maintained by this wrapper.

Different MCP registration names:

```bash
SBXW_MCP_SERVERS="my-xcode my-exa" sbxw opencode assistant
```

## Tests

```bash
TMPDIR=/tmp node --test tests/*.test.cjs
```

`TMPDIR` must be set, because the tests create their fixtures under it. Tests use a mocked `sbx`, run the in-sandbox update steps against fake OpenCode
and Copilot binaries, and exercise installation and uninstallation. The interactive
`ls` menu and the launch form need a real terminal, so they are checked by hand;
the form's keys and rows are also tested directly. Node is only a test
dependency. Live Docker and MCP connectivity must be checked separately with
your local daemon.

Not yet verified against a live `sbx`. The tests cover these with the mock only:

- `sbx exec -e`, which passes `COPILOT_CUSTOM_INSTRUCTIONS_DIRS` to Copilot.
- `sbx mount` on a stopped sandbox, for read-only instructions and `--attach`.

## References

- [Docker Sandbox usage and named reattachment](https://docs.docker.com/ai/sandboxes/usage/)
- [Docker structured output (0.48+)](https://docs.docker.com/ai/sandboxes/workflows/automation/)
- [Docker MCP support](https://docs.docker.com/ai/sandboxes/mcp/)
- [OpenCode upgrade and --major](https://dev.opencode.ai/docs/cli/#upgrade)
- [OpenCode V2 migration considerations](https://opencode.ai/v2/docs/migrate-v1)
- [OpenCode free-model environment switch](https://opencode.ai/v2/docs/models#free-models)
- [OpenCode V2 provider policies](https://opencode.ai/v2/docs/policies)
- [Copilot remote flag removal (1.0.103)](https://github.com/github/copilot-cli/blob/main/changelog.md)
- [Copilot configuration directory and settings](https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-config-dir-reference)
- [Haiku 5.5 on OpenRouter](https://openrouter.ai/anthropic/claude-haiku-5.5)
