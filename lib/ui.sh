# shellcheck shell=bash
die() {
    printf 'sbxw: %s\n' "$*" >&2
    exit 1
}

# Sets the text styles used by full-screen views. Plain text when NO_COLOR is
# set or stderr is not a terminal. Uses standard ANSI colors so it adapts to
# both light and dark terminal themes.
set_styles() {
    if [[ -n ${NO_COLOR:-} || ! -t 2 ]]; then
        style_bold='' style_dim='' style_reset=''
        style_accent='' style_green='' style_yellow='' style_red='' style_rev=''
    else
        style_bold=$'\033[1m'
        style_dim=$'\033[2m'
        style_reset=$'\033[0m'
        style_accent=$'\033[36m'
        style_green=$'\033[32m'
        style_yellow=$'\033[33m'
        style_red=$'\033[31m'
        style_rev=$'\033[7m'
    fi
}

tui_active=
tui_enter() {
    set_styles
    if [[ -z $tui_active ]]; then
        printf '\033[?1049h\033[?25l' >&2
        tui_active=1
        trap tui_leave EXIT
    fi
}

tui_leave() {
    if [[ -n $tui_active ]]; then
        printf '\033[?25h\033[?1049l' >&2
        tui_active=''
        trap - EXIT
    fi
}

# Temporarily exits the alternate screen so interactive commands (sbx secret,
# sbx mcp, text prompts) run cleanly in the normal terminal scrollback.
tui_suspend() {
    if [[ -n $tui_active ]]; then
        printf '\033[?25h\033[?1049l' >&2
        tui_active=''
    fi
}

tui_resume() {
    if [[ -z $tui_active ]]; then
        set_styles
        printf '\033[?1049h\033[?25l' >&2
        tui_active=1
        trap tui_leave EXIT
    fi
}

leave_menu() {
    tui_leave
}

tui_size() {
    local size
    size=$(stty size 2>/dev/null) || size=''
    read -r tui_rows tui_cols <<<"${size:-24 80}"
}

# Sets fitted to text cut to at most $1 characters, with a trailing ~.
clip() {
    fitted=$2
    if ((${#2} > $1)); then
        if (($1 > 1)); then
            fitted="${2:0:$(($1 - 1))}~"
        else
            fitted="${2:0:$1}"
        fi
    fi
}

# Like clip, but keeps the end of the text and marks the cut with leading dots.
clip_tail() {
    fitted=$2
    if ((${#2} > $1)); then
        if (($1 > 3)); then
            fitted="...${2:$((${#2} - $1 + 3))}"
        else
            fitted="${2:0:$1}"
        fi
    fi
}

# Replaces a leading $HOME with ~ for cleaner display.
short_path() {
    local p=$1
    if [[ -n ${HOME:-} && $p == "$HOME" ]]; then
        printf '~'
    elif [[ -n ${HOME:-} && $p == "$HOME/"* ]]; then
        printf '~/%s' "${p#"$HOME/"}"
    else
        printf '%s' "$p"
    fi
}

# Expands a leading ~ or ~/ to $HOME.
expand_tilde() {
    local p=$1
    case $p in
        '~') printf '%s' "$HOME" ;;
        '~/'*) printf '%s/%s' "$HOME" "${p#'~/'}" ;;
        *) printf '%s' "$p" ;;
    esac
}

# Prints a hairline divider of width $1 (capped at terminal width - 4).
tui_rule() {
    local w=${1:-68} max=$((tui_cols - 4)) line=''
    ((max < 20)) && max=20
    ((w > max)) && w=$max
    printf -v line '%*s' "$w" ''
    printf '  %s%s%s\n' "$style_dim" "${line// /─}" "$style_reset" >&2
}

# Draws the screen header: title on the left, optional context on the right.
tui_header() {
    local title=$1 right=${2:-} w=$((tui_cols - 4)) pad right_clipped
    ((w < 20)) && w=20
    printf '\033[H\033[2J\n' >&2
    if [[ -n $right ]]; then
        local max_right=$((w - ${#title} - 4))
        if ((max_right > 6)); then
            clip_tail "$max_right" "$right"
            right_clipped=$fitted
            pad=$((w - ${#title} - ${#right_clipped}))
            ((pad < 2)) && pad=2
            printf '  %s%s%s%*s%s%s%s\n' \
                "$style_bold" "$title" "$style_reset" \
                "$pad" '' \
                "$style_dim" "$right_clipped" "$style_reset" >&2
        else
            printf '  %s%s%s\n' "$style_bold" "$title" "$style_reset" >&2
        fi
    else
        printf '  %s%s%s\n' "$style_bold" "$title" "$style_reset" >&2
    fi
    tui_rule "$w"
}

# Draws a dimmed hint line and keybind footer at the bottom of a form/menu.
tui_footer() {
    local hint=${1:-} keys=${2:-} msg_text=${3:-} w=$((tui_cols - 4))
    ((w < 20)) && w=20
    printf '\n' >&2
    tui_rule "$w"
    if [[ -n $msg_text ]]; then
        clip "$w" "$msg_text"
        printf '  %s%s%s\n' "$style_yellow" "$fitted" "$style_reset" >&2
    elif [[ -n $hint ]]; then
        clip "$w" "$hint"
        printf '  %s%s%s\n' "$style_dim" "$fitted" "$style_reset" >&2
    else
        printf '\n' >&2
    fi
    clip "$w" "$keys"
    printf '  %s%s%s\033[J' "$style_dim" "$fitted" "$style_reset" >&2
}

# Reads one key into key: UP, DOWN, LEFT, RIGHT, PGUP, PGDN, HOME, END, ENTER,
# ESC, BACKSPACE, DELETE, EOF, IGNORE, or the character itself.
read_key() {
    local k rest='' esc_t=1
    ((BASH_VERSINFO[0] >= 4)) && esc_t=0.05
    IFS= read -rsn1 k || { key=EOF; return 0; }
    case $k in
        $'\033')
            IFS= read -rsn2 -t "$esc_t" rest || true
            case $rest in
                '[A'|'OA') key=UP ;;
                '[B'|'OB') key=DOWN ;;
                '[C'|'OC') key=RIGHT ;;
                '[D'|'OD') key=LEFT ;;
                '[H'|'OH') key=HOME ;;
                '[F'|'OF') key=END ;;
                '[5'|'[6'|'[1'|'[4'|'[3')
                    IFS= read -rsn1 -t "$esc_t" _ || true
                    case $rest in
                        '[5') key=PGUP ;;
                        '[6') key=PGDN ;;
                        '[1') key=HOME ;;
                        '[3') key=DELETE ;;
                        *) key=END ;;
                    esac
                    ;;
                '') key=ESC ;;
                *) key=IGNORE ;;
            esac
            ;;
        '') key=ENTER ;;
        $'\177'|$'\b') key=BACKSPACE ;;
        *) key=$k ;;
    esac
}

# A small cursor editor also works on macOS Bash 3, which lacks read -i.
tui_edit_line() {
    local label=$1 value=$2 pos=${#2} start width shown tail
    tui_size
    width=$((tui_cols - ${#label} - 5))
    ((width >= 10)) || width=10
    while :; do
        start=$((pos - width + 1))
        ((start >= 0)) || start=0
        shown=${value:start:width}
        tail=$((${#shown} - pos + start))
        printf '\r\033[2K  %s: %s' "$label" "$shown" >&2
        ((tail <= 0)) || printf '\033[%sD' "$tail" >&2
        read_key
        case $key in
            ENTER) prompt_value=$value; printf '\n' >&2; return 0 ;;
            ESC|EOF) printf '\n' >&2; return 1 ;;
            LEFT) ((pos <= 0)) || pos=$((pos - 1)) ;;
            RIGHT) ((pos >= ${#value})) || pos=$((pos + 1)) ;;
            HOME|$'\001') pos=0 ;;
            END|$'\005') pos=${#value} ;;
            BACKSPACE)
                if ((pos > 0)); then
                    value="${value:0:pos-1}${value:pos}"
                    pos=$((pos - 1))
                fi ;;
            DELETE) value="${value:0:pos}${value:pos+1}" ;;
            $'\025') value=${value:pos}; pos=0 ;;
            $'\013') value=${value:0:pos} ;;
            *)
                if [[ ${#key} == 1 && $key == [[:print:]] ]]; then
                    value="${value:0:pos}$key${value:pos}"
                    pos=$((pos + 1))
                fi ;;
        esac
    done
}

# Prompts for a line of text in the normal screen (suspending alt-screen cleanly
# while active). Sets prompt_value; returns 1 on EOF/cancel.
tui_prompt_line() {
    local title=$1 label=$2 default=${3:-} hint=${4:-} was_active=$tui_active
    tui_suspend
    printf '\n  %s%s%s\n' "$style_bold" "$title" "$style_reset" >&2
    [[ -z $hint ]] || printf '  %s%s%s\n' "$style_dim" "$hint" "$style_reset" >&2
    if [[ ${5:-} == edit ]]; then
        local status=0
        tui_edit_line "$label" "$default" || status=$?
        [[ -z $was_active ]] || tui_resume
        return "$status"
    fi
    if [[ -n $default ]]; then
        printf '  %s [%s]: ' "$label" "$default" >&2
    else
        printf '  %s: ' "$label" >&2
    fi
    prompt_value=''
    if ! IFS= read -er prompt_value; then
        [[ -z $was_active ]] || tui_resume
        return 1
    fi
    [[ -z $was_active ]] || tui_resume
    return 0
}

# Pauses after an external command (like sbx secret set / sbx mcp add) so the
# user can read its output before returning to the TUI.
tui_pause() {
    local label=${1:-'Press any key to return...'}
    printf '\n  %s%s%s' "$style_dim" "$label" "$style_reset" >&2
    read_key
    printf '\n' >&2
}

# Interactive single-choice picker.
# Usage: tui_pick_list TITLE SUBTITLE CURRENT_VAL -- "val|label|hint" ...
# Sets picked_value and returns 0 on selection, 1 on cancel.
tui_pick_list() {
    local title=$1 subtitle=$2 current=$3
    shift 3
    [[ ${1:-} == -- ]] && shift
    local items=("$@")
    local count=${#items[@]} sel=0 i entry val label hint marker
    for ((i = 0; i < count; i++)); do
        val=${items[i]%%|*}
        if [[ $val == "$current" ]]; then sel=$i; break; fi
    done
    tui_enter
    while :; do
        tui_size
        tui_header "$title" "$subtitle"
        printf '\n' >&2
        local cur_hint=''
        for ((i = 0; i < count; i++)); do
            entry=${items[i]}
            val=${entry%%|*}
            entry=${entry#*|}
            label=${entry%%|*}
            hint=${entry#*|}
            [[ $hint == "$label" ]] && hint=''
            marker='  '
            if ((i == sel)); then
                marker="${style_accent}› ${style_reset}"
                cur_hint=$hint
                printf '  %s%s%s%s' "$marker" "$style_bold" "$label" "$style_reset" >&2
            else
                printf '  %s%s' "$marker" "$label" >&2
            fi
            if [[ $val == "$current" ]]; then
                printf '  %s(current)%s' "$style_dim" "$style_reset" >&2
            fi
            printf '\n' >&2
        done
        tui_footer "$cur_hint" "↑/↓ move  ·  Enter select  ·  Esc back"
        read_key
        case $key in
            UP|k) sel=$(((sel + count - 1) % count)) ;;
            DOWN|j) sel=$(((sel + 1) % count)) ;;
            ENTER|' ')
                picked_value=${items[sel]%%|*}
                return 0
                ;;
            ESC|q|Q|EOF) return 1 ;;
        esac
    done
}

usage() {
    cat <<'EOF'
Usage: sbxw ls
       sbxw opencode [NAME] [--new] [--gitea] [--no-folder] [--model MODEL] [--instructions FILE] [--attach PATH...] [--ro] [--once] [--save-profile PROFILE] [-- AGENT_ARGS...]
       sbxw copilot  [NAME] [--new] [--gitea] [--no-folder] [--model MODEL] [--instructions FILE] [--attach PATH...] [--ro] [--once] [--save-profile PROFILE] [-- AGENT_ARGS...]
       sbxw --profile PROFILE [NAME] [options]
       sbxw attach NAME PATH... [--ro]
       sbxw detach NAME PATH...
       sbxw folders NAME
       sbxw -h | --help

Commands:
  (none)      In a terminal, open the sbxw menu: browse sandboxes (run, edit,
              manage folders, delete), create a new sandbox with guided
              options, or configure defaults, secrets (including Gitea), and
              MCP servers. Without a terminal, prints this help and exits 2.
  ls          In a terminal, open the sbxw menu (Up/Down or k/j move,
              PgUp/PgDn/Home/End jump, / filters, Enter opens actions, r runs,
              e edits, d deletes after confirmation, n creates, s setup, q quits).
              Without an interactive terminal, prints the list and exits.
  opencode    Open or create an OpenCode sandbox.
  copilot     Open or create a Copilot sandbox.
  attach      Attach folders to a sandbox. Each stays attached across stops and
              restarts until detached. Starts the sandbox if it is stopped.
  detach      Detach folders attached with attach or --attach.
  folders     List a sandbox's primary folder and its attached folders. Starts
              the sandbox if it is stopped.

Options for opencode and copilot:
  NAME        Sandbox to open, or to create if it does not exist. "Project A"
              becomes project-a. Names are unique across agents. If NAME is
              omitted, reopens this folder's sandbox, or prompts for a new name.
  --no-folder Create the sandbox without a host folder. Its files are deleted
              when the sandbox is removed; use sbx cp to move files in or out.
  --attach PATH
              Attach PATH before the agent starts. Repeatable. Read-write unless
              --ro is given.
  --ro        Attach the --attach folders read-only.
  --once      Attach the --attach folders for this session only. They are
              detached when the agent exits.
  -- ARGS     Pass ARGS to the agent, for example -- --continue for OpenCode
              or -- --resume for Copilot (resume the last Copilot conversation).
  --gitea     Create the sandbox with the Gitea kit, so git over HTTPS, the
              Gitea API and the tea CLI work against GITEA_HOST. Needs a Gitea
              token: sbx secret set gitea. Only applies when the sandbox is
              created. An existing sandbox without Gitea is not changed.
  --new       Create another sandbox for this folder instead of reopening the
              one that exists. If the name is taken, it gets a suffix: project-2.
              Without NAME, the folder's name is suggested.
  --instructions FILE
              Attach any .md or .txt file as native agent instructions. Only a
              cached copy is mounted, read-only, and detached on exit. The
              source folder is never mounted. Folder/tree modes were removed.
  --model M   Use model M for this launch, instead of the setting for the agent.
  --save-profile P
              Save the agent and options given on this command to profile P,
              then exit. No sandbox is created or changed. A profile does not
              store a sandbox name.
  -h, --help  Show this help.

Options for attach:
  --ro        Attach read-only. Default: read-write.

Without NAME, sbxw opens the most recently used sandbox of this agent whose
primary folder is the current folder. Use --new to create another one.

Per-sandbox settings are locked in ~/.config/sbxw/sandboxes/NAME.env (edited
through the menu's Edit screen). Profiles are KEY=value files in
~/.config/sbxw/profiles (or under $XDG_CONFIG_HOME/sbxw/profiles), and are read,
never run. Keys: agent (opencode or copilot), no-folder, gitea (true or false),
model and instructions (a file path). Start a launch from a profile with sbxw --profile NAME [SANDBOX] [options]. --model on
the command line overrides the profile's model. --gitea and --no-folder can add
to a profile, but cannot switch off a flag the profile sets. Profiles hold no
secrets.

With SBXW_HERDR=1, the agent's sbx command is started with HERDR_AGENT set to
the agent's name, for that command only.

An existing sandbox always opens as it is, regardless of the current folder.
When you open an existing sandbox from a folder it does not have, you are asked
whether to attach it: no, once, or always. The current folder becomes the
primary folder only when a sandbox is created, unless --no-folder is given.

Attached folders are recorded in /etc/sbxw/attachments.json inside the sandbox.
Folders are mounted with sbx mount and removed with sbx umount.

Every launch loads the xcode and exa MCP servers with sbx mcp load (or the
sandbox's configured list). Names of those registrations can be changed with
SBX_XCODE_MCP and SBX_EXA_MCP. OpenCode is updated and migrated from V1 to V2.
It hides free models and enables only the OpenRouter provider. Its default model
is Claude Haiku 5.5. Copilot runs with --sync-session=off and saves Auto Balance
as its default.

Settings come from ~/.config/sbxw/config (or the file named by SBXW_CONFIG).
Environment variables override the file. Each line is KEY=value, and # starts
a comment. Available settings:
  SBXW_OPENCODE_MODEL          OpenCode default model. Default openrouter/anthropic/claude-haiku-5.5.
  SBXW_OPENCODE_PROVIDERS      Providers OpenCode may use, space separated. Default openrouter.
  SBXW_OPENCODE_DEFAULT_AGENT  OpenCode default primary agent (for example build or plan).
  SBXW_OPENCODE_THEME          OpenCode TUI theme name (for example tokyonight).
  SBXW_OPENCODE_THEME_MODE     OpenCode TUI theme mode: system, dark, or light.
  SBXW_MCP_SERVERS             MCP servers to load, space separated. Default xcode exa.
  SBXW_COPILOT_MODEL           Copilot default model. Default auto.
  SBXW_COPILOT_TIER            Copilot Auto tier: efficiency, balance, or intelligence. Default balance.
  SBXW_HERDR                   Set to 1 to mark agent launches for herdr (HERDR_AGENT). Default 0.
  GITEA_HOST                   Gitea host, such as git.example.com. Read from the environment, then
                               this file. If neither has it, sbxw asks for it on the first --gitea
                               and saves it here.
EOF
}
