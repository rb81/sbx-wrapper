# shellcheck shell=bash
# Per-sandbox locked settings: ~/.config/sbxw/sandboxes/NAME.env
# Plain KEY=value data files, never sourced, no secrets.
sandbox_config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/sbxw/sandboxes"
sandbox_config_keys=' model default-agent theme theme-mode copilot-tier mcp-servers instructions instructions-mode '

sandbox_config_file() {
    local slug
    slug=$(normalize_name "$1")
    printf '%s/%s.env' "$sandbox_config_dir" "$slug"
}

reset_sandbox_config_vars() {
    sbx_cfg_model=''
    sbx_cfg_default_agent=''
    sbx_cfg_theme=''
    sbx_cfg_theme_mode=''
    sbx_cfg_copilot_tier=''
    sbx_cfg_mcp_servers=''
    sbx_cfg_instructions=''
    sbx_cfg_instructions_mode=''
}

# Loads per-sandbox settings for sandbox $1 into sbx_cfg_* variables.
load_sandbox_config() {
    local file i key value
    reset_sandbox_config_vars
    file=$(sandbox_config_file "$1")
    [[ -f $file ]] || return 0
    read_kv_file "$file" '[a-z][a-z-]*'
    for ((i = 0; i < ${#kv_keys[@]}; i++)); do
        key=${kv_keys[i]}
        value=${kv_values[i]}
        case $sandbox_config_keys in
            *" $key "*) ;;
            *) die "Unknown sandbox setting in $file: $key" ;;
        esac
        case $key in
            model)
                [[ -z $value ]] || valid_model_name "$value" ||
                    die "Invalid model in $file: $value"
                sbx_cfg_model=$value ;;
            default-agent)
                [[ -z $value ]] || valid_identifier "$value" ||
                    die "Invalid default-agent in $file: $value"
                sbx_cfg_default_agent=$value ;;
            theme)
                [[ -z $value ]] || valid_identifier "$value" ||
                    die "Invalid theme in $file: $value"
                sbx_cfg_theme=$value ;;
            theme-mode)
                case $value in
                    ''|system|dark|light) sbx_cfg_theme_mode=$value ;;
                    *) die "Invalid theme-mode in $file: $value" ;;
                esac ;;
            copilot-tier)
                case $value in
                    ''|efficiency|balance|intelligence) sbx_cfg_copilot_tier=$value ;;
                    *) die "Invalid copilot-tier in $file: $value" ;;
                esac ;;
            mcp-servers)
                sbx_cfg_mcp_servers=$value ;;
            instructions)
                [[ -z $value || $value != *:* ]] ||
                    die "Invalid instructions path in $file: $value"
                sbx_cfg_instructions=$value ;;
            instructions-mode)
                case $value in
                    ''|file|tree) sbx_cfg_instructions_mode=$value ;;
                    *) die "Invalid instructions-mode in $file: $value" ;;
                esac ;;
        esac
    done
}

# Saves sbx_cfg_* variables for sandbox $1. Removes the file when everything is
# empty so untouched sandboxes leave no clutter.
save_sandbox_config() {
    local file tmp has_any=''
    file=$(sandbox_config_file "$1")
    for val in "$sbx_cfg_model" "$sbx_cfg_default_agent" "$sbx_cfg_theme" \
        "$sbx_cfg_theme_mode" "$sbx_cfg_copilot_tier" "$sbx_cfg_mcp_servers" \
        "$sbx_cfg_instructions" "$sbx_cfg_instructions_mode"; do
        [[ -z $val ]] || { has_any=1; break; }
    done
    if [[ -z $has_any ]]; then
        rm -f -- "$file"
        return 0
    fi
    mkdir -p -- "$sandbox_config_dir"
    tmp=$(mktemp "$sandbox_config_dir/.sandbox.XXXXXX")
    {
        [[ -z $sbx_cfg_model ]] || printf 'model=%s\n' "$sbx_cfg_model"
        [[ -z $sbx_cfg_default_agent ]] || printf 'default-agent=%s\n' "$sbx_cfg_default_agent"
        [[ -z $sbx_cfg_theme ]] || printf 'theme=%s\n' "$sbx_cfg_theme"
        [[ -z $sbx_cfg_theme_mode ]] || printf 'theme-mode=%s\n' "$sbx_cfg_theme_mode"
        [[ -z $sbx_cfg_copilot_tier ]] || printf 'copilot-tier=%s\n' "$sbx_cfg_copilot_tier"
        [[ -z $sbx_cfg_mcp_servers ]] || printf 'mcp-servers=%s\n' "$sbx_cfg_mcp_servers"
        [[ -z $sbx_cfg_instructions ]] || printf 'instructions=%s\n' "$sbx_cfg_instructions"
        [[ -z $sbx_cfg_instructions_mode ]] || printf 'instructions-mode=%s\n' "$sbx_cfg_instructions_mode"
    } > "$tmp"
    mv -- "$tmp" "$file"
}

delete_sandbox_config() {
    local file
    file=$(sandbox_config_file "$1")
    rm -f -- "$file"
}

# Prints a compact one-line summary of custom locked settings for sandbox $1.
sandbox_config_summary() {
    local name=$1 parts=()
    load_sandbox_config "$name"
    [[ -z $sbx_cfg_model ]] || parts+=("model:$sbx_cfg_model")
    [[ -z $sbx_cfg_instructions ]] || parts+=("AGENTS.md:${sbx_cfg_instructions_mode:-file}")
    [[ -z $sbx_cfg_default_agent ]] || parts+=("agent:$sbx_cfg_default_agent")
    [[ -z $sbx_cfg_theme ]] || parts+=("theme:$sbx_cfg_theme")
    [[ -z $sbx_cfg_mcp_servers ]] || parts+=("mcp:$sbx_cfg_mcp_servers")
    if ((${#parts[@]} > 0)); then
        local out=${parts[0]} i
        for ((i = 1; i < ${#parts[@]}; i++)); do
            out="$out · ${parts[i]}"
        done
        printf '%s' "$out"
    fi
}

# Applies loaded sbx_cfg_* values for agent $1 onto the effective launch
# settings, while respecting explicit CLI overrides for this run.
apply_sandbox_config() {
    local agent=$1 item
    if [[ -n $sbx_cfg_model && -z ${model_override:-} ]]; then
        case $agent in
            opencode) SBXW_OPENCODE_MODEL=$sbx_cfg_model ;;
            copilot) SBXW_COPILOT_MODEL=$sbx_cfg_model ;;
        esac
    fi
    if [[ $agent == opencode ]]; then
        [[ -z $sbx_cfg_default_agent ]] || SBXW_OPENCODE_DEFAULT_AGENT=$sbx_cfg_default_agent
        [[ -z $sbx_cfg_theme ]] || SBXW_OPENCODE_THEME=$sbx_cfg_theme
        [[ -z $sbx_cfg_theme_mode ]] || SBXW_OPENCODE_THEME_MODE=$sbx_cfg_theme_mode
    elif [[ $agent == copilot ]]; then
        [[ -z $sbx_cfg_copilot_tier ]] || SBXW_COPILOT_TIER=$sbx_cfg_copilot_tier
    fi
    if [[ -n $sbx_cfg_mcp_servers ]]; then
        if [[ $sbx_cfg_mcp_servers == none ]]; then
            mcp_servers=()
        else
            read -r -a mcp_servers <<<"$sbx_cfg_mcp_servers"
            for item in "${mcp_servers[@]}"; do
                valid_identifier "$item" || die "Invalid MCP server name in sandbox config: $item"
            done
        fi
    fi
    if [[ -z ${instructions_path:-} && -n $sbx_cfg_instructions ]]; then
        instructions_path=$sbx_cfg_instructions
        instructions_mode=${sbx_cfg_instructions_mode:-file}
    fi
}
