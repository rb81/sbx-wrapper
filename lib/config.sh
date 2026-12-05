# shellcheck shell=bash
config_file=${SBXW_CONFIG:-"${XDG_CONFIG_HOME:-$HOME/.config}/sbxw/config"}
setting_keys=' SBXW_OPENCODE_MODEL SBXW_OPENCODE_PROVIDERS SBXW_OPENCODE_DEFAULT_AGENT SBXW_OPENCODE_THEME SBXW_OPENCODE_THEME_MODE SBXW_MCP_SERVERS SBXW_COPILOT_MODEL SBXW_COPILOT_TIER SBXW_HERDR GITEA_HOST '

# Reads KEY=value lines from file $1 into kv_keys and kv_values. Blank lines and
# # comments are skipped. Keys must match the extended regex $2, or the file is
# rejected. Values are trimmed, and surrounding double quotes are removed.
read_kv_file() {
    local file=$1 pattern=$2 line key raw value
    kv_keys=()
    kv_values=()
    while IFS= read -r line || [[ -n $line ]]; do
        line=${line%$'\r'}
        [[ $line =~ ^[[:space:]]*$ || $line =~ ^[[:space:]]*# ]] && continue
        [[ $line =~ ^[[:space:]]*([^=[:space:]]+)[[:space:]]*=(.*)$ ]] ||
            die "Invalid line in $file: $line"
        key=${BASH_REMATCH[1]}
        raw=${BASH_REMATCH[2]}
        [[ $key =~ ^($pattern)$ ]] || die "Invalid line in $file: $line"
        value=$(printf '%s' "$raw" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')
        case $value in
            \"*\") value=${value#\"}; value=${value%\"} ;;
        esac
        kv_keys+=("$key")
        kv_values+=("$value")
    done < "$file"
}

load_config() {
    local i key
    [[ -f $config_file ]] || return 0
    read_kv_file "$config_file" 'SBXW_[A-Z_]+|GITEA_HOST'
    for ((i = 0; i < ${#kv_keys[@]}; i++)); do
        key=${kv_keys[i]}
        case $setting_keys in
            *" $key "*) ;;
            *) die "Unknown setting in $config_file: $key" ;;
        esac
        if [[ -z ${!key+x} ]]; then
            printf -v "$key" '%s' "${kv_values[i]}"
        fi
    done
}

apply_defaults() {
    : "${SBXW_OPENCODE_MODEL:=openrouter/anthropic/claude-haiku-5.5}"
    : "${SBXW_OPENCODE_PROVIDERS:=openrouter}"
    : "${SBXW_OPENCODE_DEFAULT_AGENT:=}"
    : "${SBXW_OPENCODE_THEME:=}"
    : "${SBXW_OPENCODE_THEME_MODE:=}"
    : "${SBXW_MCP_SERVERS:=${SBX_XCODE_MCP:-xcode} ${SBX_EXA_MCP:-exa}}"
    : "${SBXW_COPILOT_MODEL:=auto}"
    : "${SBXW_COPILOT_TIER:=balance}"
    : "${SBXW_HERDR:=0}"
}

valid_model_name() {
    [[ $1 =~ ^[A-Za-z0-9._/:-]+$ ]]
}

valid_identifier() {
    [[ $1 =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]
}

valid_gitea_host() {
    [[ $1 =~ ^[A-Za-z0-9][A-Za-z0-9.-]*(:[0-9]{1,5})?$ ]]
}

validate_settings() {
    local item
    valid_model_name "$SBXW_OPENCODE_MODEL" ||
        die "SBXW_OPENCODE_MODEL contains characters that are not allowed."
    read -r -a opencode_providers <<<"$SBXW_OPENCODE_PROVIDERS"
    [[ ${#opencode_providers[@]} -gt 0 ]] ||
        die "SBXW_OPENCODE_PROVIDERS needs at least one provider."
    for item in "${opencode_providers[@]}"; do
        [[ $item =~ ^[a-z0-9][a-z0-9._-]*$ ]] || die "Invalid provider name: $item"
    done
    if [[ -n ${SBXW_OPENCODE_DEFAULT_AGENT:-} ]]; then
        valid_identifier "$SBXW_OPENCODE_DEFAULT_AGENT" ||
            die "Invalid SBXW_OPENCODE_DEFAULT_AGENT: $SBXW_OPENCODE_DEFAULT_AGENT"
    fi
    if [[ -n ${SBXW_OPENCODE_THEME:-} ]]; then
        valid_identifier "$SBXW_OPENCODE_THEME" ||
            die "Invalid SBXW_OPENCODE_THEME: $SBXW_OPENCODE_THEME"
    fi
    if [[ -n ${SBXW_OPENCODE_THEME_MODE:-} ]]; then
        case $SBXW_OPENCODE_THEME_MODE in
            system|dark|light) ;;
            *) die "SBXW_OPENCODE_THEME_MODE must be system, dark, or light." ;;
        esac
    fi
    if [[ $SBXW_MCP_SERVERS == none ]]; then
        mcp_servers=()
    else
        read -r -a mcp_servers <<<"$SBXW_MCP_SERVERS"
        [[ ${#mcp_servers[@]} -gt 0 ]] || die "SBXW_MCP_SERVERS needs at least one server (or none)."
        for item in "${mcp_servers[@]}"; do
            valid_identifier "$item" || die "Invalid MCP server name: $item"
        done
    fi
    valid_model_name "$SBXW_COPILOT_MODEL" ||
        die "SBXW_COPILOT_MODEL contains characters that are not allowed."
    case $SBXW_COPILOT_TIER in
        efficiency|balance|intelligence) ;;
        *) die "SBXW_COPILOT_TIER must be efficiency, balance, or intelligence." ;;
    esac
    case $SBXW_HERDR in
        0|1) ;;
        *) die "SBXW_HERDR must be 0 or 1." ;;
    esac
    if [[ -n ${GITEA_HOST:-} ]]; then
        valid_gitea_host "$GITEA_HOST" ||
            die "Invalid GITEA_HOST: $GITEA_HOST. Use a host name, optionally with a port, such as git.example.com."
    fi
}

# Writes KEY=value to the config file, replacing any earlier line for KEY.
save_setting() {
    local key=$1 value=$2 dir tmp
    dir=$(dirname -- "$config_file")
    mkdir -p -- "$dir"
    tmp=$(mktemp "$dir/.sbxw-config.XXXXXX")
    {
        if [[ -f $config_file ]]; then
            grep -v -E "^[[:space:]]*${key}[[:space:]]*=" -- "$config_file" || true
        fi
        printf '%s=%s\n' "$key" "$value"
    } > "$tmp"
    mv -- "$tmp" "$config_file"
}

# Removes KEY from the config file, restoring the built-in default.
unset_setting() {
    local key=$1 dir tmp
    [[ -f $config_file ]] || return 0
    dir=$(dirname -- "$config_file")
    tmp=$(mktemp "$dir/.sbxw-config.XXXXXX")
    grep -v -E "^[[:space:]]*${key}[[:space:]]*=" -- "$config_file" > "$tmp" || true
    mv -- "$tmp" "$config_file"
}
