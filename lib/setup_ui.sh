# shellcheck shell=bash
# Shared pickers and the Settings & Setup screens (Defaults, Secrets, MCPs).

# Lists registered MCP server names from `sbx mcp ls -q`, one per line.
list_registered_mcps() {
    sbx mcp ls -q 2>/dev/null | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' | grep -E '^[A-Za-z0-9][A-Za-z0-9._-]*$' || true
}

# Reusable OpenCode default_agent picker. Sets picked_value (empty = default).
pick_opencode_agent() {
    local current=$1 allow_default=${2:-1} items=()
    if [[ $allow_default == 1 ]]; then
        items+=("|(use default)|Use global default (${SBXW_OPENCODE_DEFAULT_AGENT:-OpenCode built-in})")
    else
        items+=("|(OpenCode built-in)|Do not override default_agent")
    fi
    items+=(
        "build|build|Default coding agent with full edit and shell tools"
        "plan|plan|Read-only planning and exploration agent"
        "__custom__|Custom agent name...|Enter the name of any custom agent defined in OpenCode"
    )
    tui_pick_list "sbxw  ·  Default agent" "OpenCode" "$current" -- "${items[@]}" || return 1
    if [[ $picked_value == __custom__ ]]; then
        tui_prompt_line "Custom OpenCode agent" "Agent name" "$current" \
            "Letters, numbers, dots, dashes, or underscores." || return 1
        prompt_value=${prompt_value//[[:space:]]/}
        [[ -z $prompt_value ]] && { picked_value=''; return 0; }
        valid_identifier "$prompt_value" || {
            tui_suspend
            printf '  %sInvalid agent name: %s%s\n' "$style_yellow" "$prompt_value" "$style_reset" >&2
            tui_pause
            tui_resume
            return 1
        }
        picked_value=$prompt_value
    fi
    return 0
}

# Reusable OpenCode theme picker. Sets picked_value (empty = default).
pick_opencode_theme() {
    local current=$1 allow_default=${2:-1} items=()
    if [[ $allow_default == 1 ]]; then
        items+=("|(use default)|Use global default (${SBXW_OPENCODE_THEME:-OpenCode built-in})")
    else
        items+=("|(OpenCode built-in)|Do not override theme in cli.json")
    fi
    items+=(
        "opencode|opencode|OpenCode's built-in default theme"
        "system|system|Derive colors from your terminal palette"
        "tokyonight|tokyonight|Tokyo Night"
        "catppuccin|catppuccin|Catppuccin"
        "dracula|dracula|Dracula"
        "gruvbox|gruvbox|Gruvbox"
        "nord|nord|Nord"
        "one-dark|one-dark|One Dark"
        "rosepine|rosepine|Rosé Pine"
        "solarized|solarized|Solarized"
        "__custom__|Custom theme name...|Enter any installed or custom OpenCode theme ID"
    )
    tui_pick_list "sbxw  ·  Theme" "OpenCode CLI" "$current" -- "${items[@]}" || return 1
    if [[ $picked_value == __custom__ ]]; then
        tui_prompt_line "Custom OpenCode theme" "Theme name" "$current" \
            "Matches theme.name in OpenCode cli.json." || return 1
        prompt_value=${prompt_value//[[:space:]]/}
        [[ -z $prompt_value ]] && { picked_value=''; return 0; }
        valid_identifier "$prompt_value" || {
            tui_suspend
            printf '  %sInvalid theme name: %s%s\n' "$style_yellow" "$prompt_value" "$style_reset" >&2
            tui_pause
            tui_resume
            return 1
        }
        picked_value=$prompt_value
    fi
    return 0
}

# Reusable OpenCode theme mode picker. Sets picked_value.
pick_opencode_theme_mode() {
    local current=$1 allow_default=${2:-1} items=()
    if [[ $allow_default == 1 ]]; then
        items+=("|(use default)|Use global default (${SBXW_OPENCODE_THEME_MODE:-system})")
    else
        items+=("|(OpenCode built-in)|Do not override theme.mode")
    fi
    items+=(
        "system|system|Follow your terminal's light or dark appearance"
        "dark|dark|Always use dark mode"
        "light|light|Always use light mode"
    )
    tui_pick_list "sbxw  ·  Theme mode" "OpenCode CLI" "$current" -- "${items[@]}"
}

# Reusable Copilot Auto tier picker. Sets picked_value.
pick_copilot_tier() {
    local current=$1 allow_default=${2:-1} items=()
    if [[ $allow_default == 1 ]]; then
        items+=("|(use default)|Use global default ($SBXW_COPILOT_TIER)")
    fi
    items+=(
        "efficiency|efficiency|Faster, lower-cost models"
        "balance|balance|Balanced speed and capability (default)"
        "intelligence|intelligence|Highest capability models"
    )
    tui_pick_list "sbxw  ·  Copilot Auto tier" "Copilot" "$current" -- "${items[@]}"
}

# Checkbox picker for MCP servers.
# Args: TITLE CURRENT_LIST [ALLOW_DEFAULT=1]
# Sets picked_mcp_servers (empty = use default, "none" = none, or space-separated list).
pick_mcp_servers() {
    local title=$1 current=$2 allow_default=${3:-1}
    local pool=() selected=() srv line i sel=0 count key msg=''
    local effective=$current
    [[ -n $effective || $allow_default == 0 ]] || effective=$SBXW_MCP_SERVERS

    while IFS= read -r srv; do
        [[ -n $srv ]] || continue
        case " ${pool[*]:-} " in
            *" $srv "*) ;;
            *) pool+=("$srv") ;;
        esac
    done < <(list_registered_mcps)

    if [[ $effective != none ]]; then
        for srv in $effective; do
            case " ${pool[*]:-} " in
                *" $srv "*) ;;
                *) pool+=("$srv") ;;
            esac
            selected+=("$srv")
        done
    fi

    tui_enter
    while :; do
        tui_size
        tui_header "$title" "MCP servers"
        printf '\n' >&2
        count=${#pool[@]}
        if ((count == 0)); then
            printf '  %sNo MCP servers registered yet. Add one in Settings → MCP servers, or press a to enter a name.%s\n' \
                "$style_dim" "$style_reset" >&2
        else
            ((sel >= count)) && sel=$((count - 1))
            ((sel < 0)) && sel=0
            for ((i = 0; i < count; i++)); do
                srv=${pool[i]}
                local box='[ ]' marker='  '
                case " ${selected[*]:-} " in
                    *" $srv "*) box="${style_green}[x]${style_reset}" ;;
                esac
                if ((i == sel)); then
                    marker="${style_accent}› ${style_reset}"
                    printf '  %s%s %s%s%s\n' "$marker" "$box" "$style_bold" "$srv" "$style_reset" >&2
                else
                    printf '  %s%s %s\n' "$marker" "$box" "$srv" >&2
                fi
            done
        fi
        local hint="Space toggles a server. Uncheck all for none."
        local footer="↑/↓ move  ·  Space toggle  ·  a add name  ·  Enter save"
        if [[ $allow_default == 1 ]]; then
            footer="$footer  ·  d reset default"
        fi
        footer="$footer  ·  Esc cancel"
        tui_footer "$hint" "$footer" "$msg"
        msg=''
        read_key
        case $key in
            UP|k) ((count > 0)) && sel=$(((sel + count - 1) % count)) ;;
            DOWN|j) ((count > 0)) && sel=$(((sel + 1) % count)) ;;
            ' ')
                if ((count > 0)); then
                    srv=${pool[sel]}
                    local next=() found_srv='' s
                    for s in ${selected[@]+"${selected[@]}"}; do
                        if [[ $s == "$srv" ]]; then found_srv=1; else next+=("$s"); fi
                    done
                    [[ -n $found_srv ]] || next+=("$srv")
                    selected=(${next[@]+"${next[@]}"})
                fi
                ;;
            a|A)
                if tui_prompt_line "Add MCP server name" "Server name" "" \
                    "Must match a name registered with sbx mcp add."; then
                    prompt_value=${prompt_value//[[:space:]]/}
                    if [[ -n $prompt_value ]]; then
                        if valid_identifier "$prompt_value"; then
                            case " ${pool[*]:-} " in
                                *" $prompt_value "*) ;;
                                *) pool+=("$prompt_value") ;;
                            esac
                            case " ${selected[*]:-} " in
                                *" $prompt_value "*) ;;
                                *) selected+=("$prompt_value") ;;
                            esac
                        else
                            msg="Invalid MCP server name: $prompt_value"
                        fi
                    fi
                fi
                ;;
            d|D)
                if [[ $allow_default == 1 ]]; then
                    picked_mcp_servers=''
                    return 0
                fi
                ;;
            ENTER)
                if ((${#selected[@]} == 0)); then
                    picked_mcp_servers=none
                else
                    picked_mcp_servers="${selected[*]}"
                fi
                return 0
                ;;
            ESC|q|Q|EOF) return 1 ;;
        esac
    done
}

# Configures AGENTS.md source folder & mode interactively.
# Args: CURRENT_PATH CURRENT_MODE DEFAULT_DIR
# Sets picked_instructions_path and picked_instructions_mode. Returns 0 or 1.
configure_instructions_tui() {
    local cur_path=$1 cur_mode=${2:-file} fallback_dir=${3:-$workspace}
    local current_choice=off
    [[ -z $cur_path ]] || current_choice=$cur_mode
    tui_pick_list "sbxw  ·  Instructions (AGENTS.md)" "Read-only copy" "$current_choice" -- \
        "off|Off (none)|Do not mount an extra AGENTS.md" \
        "file|Single file (file mode)|Mount a read-only copy of PATH/AGENTS.md" \
        "tree|Folder tree (tree mode)|Combine every AGENTS.md below PATH in path order, read-only" || return 1

    if [[ $picked_value == off ]]; then
        picked_instructions_path=''
        picked_instructions_mode=''
        return 0
    fi
    local chosen_mode=$picked_value
    local suggest=${cur_path:-$fallback_dir}
    local raw expanded resolved
    while :; do
        tui_prompt_line "Instructions source folder ($chosen_mode mode)" "Folder path" \
            "$(short_path "$suggest")" \
            "The source folder is never mounted; only a generated AGENTS.md copy is mounted read-only." || return 1
        raw=${prompt_value:-$suggest}
        expanded=$(expand_tilde "$raw")
        if [[ -z $expanded || $expanded == *:* || ! -d $expanded ]]; then
            tui_suspend
            printf '  %sNot a valid folder: %s%s\n' "$style_yellow" "$expanded" "$style_reset" >&2
            tui_pause "Press any key to try again..."
            tui_resume
            continue
        fi
        resolved=$(cd -- "$expanded" && pwd -P)
        if [[ $chosen_mode == file && ! -f $resolved/AGENTS.md ]]; then
            tui_suspend
            printf '  %sNo AGENTS.md found in %s.%s\n' "$style_yellow" "$resolved" "$style_reset" >&2
            printf '  Keep this path anyway (you can add AGENTS.md before launching)? [y/N]: ' >&2
            local yn=''
            IFS= read -r yn || yn=''
            tui_resume
            case $yn in
                y|Y|yes|YES|Yes) ;;
                *) continue ;;
            esac
        elif [[ $chosen_mode == tree ]]; then
            local any_md
            any_md=$(find "$resolved" -name AGENTS.md -type f 2>/dev/null | head -n 1 || true)
            if [[ -z $any_md ]]; then
                tui_suspend
                printf '  %sNo AGENTS.md found anywhere under %s.%s\n' "$style_yellow" "$resolved" "$style_reset" >&2
                printf '  Keep this path anyway? [y/N]: ' >&2
                local yn=''
                IFS= read -r yn || yn=''
                tui_resume
                case $yn in
                    y|Y|yes|YES|Yes) ;;
                    *) continue ;;
                esac
            fi
        fi
        picked_instructions_path=$resolved
        picked_instructions_mode=$chosen_mode
        return 0
    done
}

# Settings & Setup hub menu.
setup_hub_menu() {
    while :; do
        local gitea_status="not set"
        if [[ -n ${GITEA_HOST:-} ]]; then
            gitea_status="$GITEA_HOST"
            gitea_has_secret && gitea_status="$gitea_status · token ok" || gitea_status="$gitea_status · no token"
        fi
        tui_pick_list "sbxw  ·  Settings & Setup" "$(short_path "$config_file")" "" -- \
            "defaults|Global defaults|OpenCode model, default agent, theme, Copilot tier, MCPs, Gitea host" \
            "secrets|Secrets & Gitea ($gitea_status)|View and store API keys, guided Gitea setup, custom secrets" \
            "mcp|MCP servers|List, register, authorize, and remove MCP servers in sbx" \
            "back|Back|Return to the sandbox menu" || return 0
        case $picked_value in
            defaults) setup_defaults_menu ;;
            secrets) setup_secrets_menu ;;
            mcp) setup_mcp_menu ;;
            back) return 0 ;;
        esac
    done
}

# Interactive editor for ~/.config/sbxw/config global defaults.
setup_defaults_menu() {
    local sel=0 msg='' key
    local keys=(oc_model oc_providers oc_agent oc_theme oc_theme_mode cp_model cp_tier mcps gitea_host back)
    local count=${#keys[@]}
    tui_enter
    while :; do
        tui_size
        tui_header "sbxw  ·  Global defaults" "$(short_path "$config_file")"
        printf '\n' >&2
        local i k label val hint cur_hint='' marker
        for ((i = 0; i < count; i++)); do
            k=${keys[i]}
            case $k in
                oc_model)
                    label="OpenCode model"
                    val="$SBXW_OPENCODE_MODEL"
                    hint="Default model for new OpenCode sessions (SBXW_OPENCODE_MODEL)" ;;
                oc_providers)
                    label="OpenCode providers"
                    val="$SBXW_OPENCODE_PROVIDERS"
                    hint="Space-separated allowed providers; all others are denied (SBXW_OPENCODE_PROVIDERS)" ;;
                oc_agent)
                    label="OpenCode default agent"
                    val="${SBXW_OPENCODE_DEFAULT_AGENT:-(built-in)}"
                    hint="Default primary agent in OpenCode, e.g. build or plan (SBXW_OPENCODE_DEFAULT_AGENT)" ;;
                oc_theme)
                    label="OpenCode theme"
                    val="${SBXW_OPENCODE_THEME:-(built-in)}"
                    hint="OpenCode TUI theme name via cli.json (SBXW_OPENCODE_THEME)" ;;
                oc_theme_mode)
                    label="OpenCode theme mode"
                    val="${SBXW_OPENCODE_THEME_MODE:-(built-in)}"
                    hint="OpenCode TUI color mode: system, dark, or light (SBXW_OPENCODE_THEME_MODE)" ;;
                cp_model)
                    label="Copilot model"
                    val="$SBXW_COPILOT_MODEL"
                    hint="Default Copilot model written to settings.json (SBXW_COPILOT_MODEL)" ;;
                cp_tier)
                    label="Copilot Auto tier"
                    val="$SBXW_COPILOT_TIER"
                    hint="Copilot Auto tier: efficiency, balance, or intelligence (SBXW_COPILOT_TIER)" ;;
                mcps)
                    label="Default MCP servers"
                    val="$SBXW_MCP_SERVERS"
                    hint="Loaded on every launch unless a sandbox overrides them (SBXW_MCP_SERVERS)" ;;
                gitea_host)
                    label="Gitea host"
                    val="${GITEA_HOST:-(not set)}"
                    hint="Hostname (optional :port) for the Gitea kit, without https:// (GITEA_HOST)" ;;
                back)
                    label="Back"
                    val=""
                    hint="Return to Settings & Setup" ;;
            esac
            marker='  '
            if ((i == sel)); then
                marker="${style_accent}› ${style_reset}"
                cur_hint=$hint
                if [[ $k == back ]]; then
                    printf '\n  %s%s%s%s\n' "$marker" "$style_bold" "$label" "$style_reset" >&2
                else
                    printf '  %s%s%-24s%s %s\n' "$marker" "$style_bold" "$label" "$style_reset" "$val" >&2
                fi
            else
                if [[ $k == back ]]; then
                    printf '\n  %s%s\n' "$marker" "$label" >&2
                else
                    printf '  %s%-24s %s%s%s\n' "$marker" "$label" "$style_dim" "$val" "$style_reset" >&2
                fi
            fi
        done
        tui_footer "$cur_hint" "↑/↓ move  ·  Enter edit  ·  Esc back" "$msg"
        msg=''
        read_key
        case $key in
            UP|k) sel=$(((sel + count - 1) % count)) ;;
            DOWN|j) sel=$(((sel + 1) % count)) ;;
            ESC|q|Q|EOF) return 0 ;;
            ENTER|' ')
                case ${keys[sel]} in
                    oc_model)
                        if tui_prompt_line "OpenCode default model" "Model (empty = reset)" "$SBXW_OPENCODE_MODEL" \
                            "Format: provider/model, e.g. openrouter/anthropic/claude-haiku-5.5"; then
                            if [[ -z $prompt_value ]]; then
                                unset_setting SBXW_OPENCODE_MODEL
                                SBXW_OPENCODE_MODEL=openrouter/anthropic/claude-haiku-5.5
                                msg="Reset OpenCode model to default."
                            elif valid_model_name "$prompt_value"; then
                                SBXW_OPENCODE_MODEL=$prompt_value
                                save_setting SBXW_OPENCODE_MODEL "$prompt_value"
                                msg="Saved OpenCode model."
                            else
                                msg="Invalid model name."
                            fi
                        fi ;;
                    oc_providers)
                        if tui_prompt_line "OpenCode allowed providers" "Providers, space separated" "$SBXW_OPENCODE_PROVIDERS" \
                            "Only these providers are allowed in OpenCode; others are denied."; then
                            if [[ -n $prompt_value ]]; then
                                local ok=1 p
                                for p in $prompt_value; do
                                    [[ $p =~ ^[a-z0-9][a-z0-9._-]*$ ]] || { ok=0; break; }
                                done
                                if ((ok)); then
                                    SBXW_OPENCODE_PROVIDERS=$prompt_value
                                    read -r -a opencode_providers <<<"$SBXW_OPENCODE_PROVIDERS"
                                    save_setting SBXW_OPENCODE_PROVIDERS "$prompt_value"
                                    msg="Saved OpenCode providers."
                                else
                                    msg="Invalid provider name (use lowercase letters, numbers, . _ -)."
                                fi
                            fi
                        fi ;;
                    oc_agent)
                        if pick_opencode_agent "${SBXW_OPENCODE_DEFAULT_AGENT:-}" 0; then
                            SBXW_OPENCODE_DEFAULT_AGENT=$picked_value
                            if [[ -n $picked_value ]]; then
                                save_setting SBXW_OPENCODE_DEFAULT_AGENT "$picked_value"
                                msg="Saved default agent: $picked_value."
                            else
                                unset_setting SBXW_OPENCODE_DEFAULT_AGENT
                                msg="Cleared default agent."
                            fi
                        fi ;;
                    oc_theme)
                        if pick_opencode_theme "${SBXW_OPENCODE_THEME:-}" 0; then
                            SBXW_OPENCODE_THEME=$picked_value
                            if [[ -n $picked_value ]]; then
                                save_setting SBXW_OPENCODE_THEME "$picked_value"
                                msg="Saved theme: $picked_value."
                            else
                                unset_setting SBXW_OPENCODE_THEME
                                msg="Cleared theme."
                            fi
                        fi ;;
                    oc_theme_mode)
                        if pick_opencode_theme_mode "${SBXW_OPENCODE_THEME_MODE:-}" 0; then
                            SBXW_OPENCODE_THEME_MODE=$picked_value
                            if [[ -n $picked_value ]]; then
                                save_setting SBXW_OPENCODE_THEME_MODE "$picked_value"
                                msg="Saved theme mode: $picked_value."
                            else
                                unset_setting SBXW_OPENCODE_THEME_MODE
                                msg="Cleared theme mode."
                            fi
                        fi ;;
                    cp_model)
                        if tui_prompt_line "Copilot default model" "Model (empty = reset)" "$SBXW_COPILOT_MODEL"; then
                            if [[ -z $prompt_value ]]; then
                                unset_setting SBXW_COPILOT_MODEL
                                SBXW_COPILOT_MODEL=auto
                                msg="Reset Copilot model to auto."
                            elif valid_model_name "$prompt_value"; then
                                SBXW_COPILOT_MODEL=$prompt_value
                                save_setting SBXW_COPILOT_MODEL "$prompt_value"
                                msg="Saved Copilot model."
                            else
                                msg="Invalid model name."
                            fi
                        fi ;;
                    cp_tier)
                        if pick_copilot_tier "$SBXW_COPILOT_TIER" 0; then
                            SBXW_COPILOT_TIER=$picked_value
                            save_setting SBXW_COPILOT_TIER "$picked_value"
                            msg="Saved Copilot tier: $picked_value."
                        fi ;;
                    mcps)
                        if pick_mcp_servers "sbxw  ·  Default MCP servers" "$SBXW_MCP_SERVERS" 0; then
                            SBXW_MCP_SERVERS=$picked_mcp_servers
                            if [[ $SBXW_MCP_SERVERS == none ]]; then
                                mcp_servers=()
                            else
                                read -r -a mcp_servers <<<"$SBXW_MCP_SERVERS"
                            fi
                            save_setting SBXW_MCP_SERVERS "$SBXW_MCP_SERVERS"
                            msg="Saved default MCP servers."
                        fi ;;
                    gitea_host)
                        if tui_prompt_line "Gitea host" "Host without https:// (empty = clear)" "${GITEA_HOST:-}" \
                            "For example git.example.com or git.example.com:3000."; then
                            prompt_value=${prompt_value//[[:space:]]/}
                            if [[ -z $prompt_value ]]; then
                                GITEA_HOST=''
                                unset_setting GITEA_HOST
                                msg="Cleared GITEA_HOST."
                            elif valid_gitea_host "$prompt_value"; then
                                GITEA_HOST=$prompt_value
                                save_setting GITEA_HOST "$prompt_value"
                                msg="Saved GITEA_HOST=$prompt_value."
                            else
                                msg="Invalid Gitea host (omit https:// and any path)."
                            fi
                        fi ;;
                    back) return 0 ;;
                esac
                ;;
        esac
    done
}

# Secrets & Gitea manager (runs sbx secret commands directly in the terminal so
# secret values never pass through sbxw variables or argv).
setup_secrets_menu() {
    while :; do
        tui_pick_list "sbxw  ·  Secrets & Gitea" "Managed by sbx keychain" "" -- \
            "ls|View stored secrets|Run sbx secret ls to see global and sandbox secrets" \
            "gitea|Guided Gitea setup|Configure GITEA_HOST and store kit or custom Gitea token" \
            "service|Add or update service secret|openrouter, anthropic, openai, github, gitea, ..." \
            "custom|Add custom secret (set-custom)|Bind a token to a host, env var, and HTTP header" \
            "import|Import from host environment|Scan current shell env vars with sbx secret import" \
            "rm|Remove a secret|Delete a stored global or sandbox-scoped secret" \
            "back|Back|Return to Settings & Setup" || return 0
        case $picked_value in
            ls)
                tui_suspend
                printf '\n  %sStored secrets (sbx secret ls)%s\n\n' "$style_bold" "$style_reset" >&2
                sbx secret ls || true
                tui_pause
                tui_resume ;;
            gitea)
                gitea_setup_tui || true ;;
            service)
                setup_service_secret_tui ;;
            custom)
                setup_custom_secret_tui ;;
            import)
                tui_suspend
                printf '\n  %sImport secrets from environment (sbx secret import)%s\n\n' "$style_bold" "$style_reset" >&2
                sbx secret import || true
                tui_pause
                tui_resume ;;
            rm)
                setup_remove_secret_tui ;;
            back) return 0 ;;
        esac
    done
}

setup_service_secret_tui() {
    tui_pick_list "sbxw  ·  Choose secret service" "sbx secret set" "" -- \
        "openrouter|openrouter|OpenRouter API key (default OpenCode provider)" \
        "anthropic|anthropic|Anthropic API key" \
        "openai|openai|OpenAI API key" \
        "github|github|GitHub token (for gh CLI & git)" \
        "gitea|gitea|Gitea token (for the Gitea kit)" \
        "google|google|Google AI / Gemini API key" \
        "xai|xai|xAI API key" \
        "__custom__|Other service name...|Enter any kit or mcp:<server>:<key> service name" || return 0
    local service=$picked_value
    if [[ $service == __custom__ ]]; then
        tui_prompt_line "Service secret name" "Service name" "" \
            "For example: mistral, groq, or mcp:acme:api-key" || return 0
        service=${prompt_value//[[:space:]]/}
        [[ -n $service ]] || return 0
    fi
    local scope_args=() scope_name='' src_mode='' ref='' cmd=''
    tui_suspend
    printf '\n  %sConfigure secret: %s%s\n' "$style_bold" "$service" "$style_reset" >&2
    printf '  Scope to one sandbox name (leave empty for global): ' >&2
    IFS= read -r scope_name || { tui_resume; return 0; }
    [[ -z $scope_name ]] || scope_args=(--sandbox "$scope_name")
    printf '  Secret source: [1] Prompt for value (default)  [2] 1Password/AWS --ref  [3] Shell --command\n' >&2
    printf '  Choice [1]: ' >&2
    IFS= read -r src_mode || { tui_resume; return 0; }
    src_mode=${src_mode:-1}
    case $src_mode in
        1)
            sbx secret set "$service" ${scope_args[@]+"${scope_args[@]}"} || true ;;
        2)
            printf '  Reference (e.g. op://Vault/Item/field or arn:aws:secretsmanager:...): ' >&2
            IFS= read -r ref || { tui_resume; return 0; }
            [[ -z $ref ]] || sbx secret set "$service" --ref "$ref" ${scope_args[@]+"${scope_args[@]}"} || true ;;
        3)
            printf '  Command (e.g. gh auth token): ' >&2
            IFS= read -r cmd || { tui_resume; return 0; }
            [[ -z $cmd ]] || sbx secret set "$service" --command "$cmd" ${scope_args[@]+"${scope_args[@]}"} || true ;;
    esac
    tui_pause
    tui_resume
}

setup_custom_secret_tui() {
    local host env_name header scope_name src_mode ref cmd
    tui_suspend
    printf '\n  %sAdd custom secret (sbx secret set-custom)%s\n' "$style_bold" "$style_reset" >&2
    printf '  %sInjects a host-held secret into HTTPS requests to a target domain.%s\n\n' "$style_dim" "$style_reset" >&2
    printf '  Target host (e.g. api.example.com or *.example.com): ' >&2
    IFS= read -r host || { tui_resume; return 0; }
    host=${host//[[:space:]]/}
    [[ -n $host ]] || { tui_resume; return 0; }
    printf '  Environment variable inside sandbox (e.g. API_KEY): ' >&2
    IFS= read -r env_name || { tui_resume; return 0; }
    env_name=${env_name//[[:space:]]/}
    [[ -n $env_name ]] || { tui_resume; return 0; }
    printf '  HTTP header name (leave empty for sbx default headers, e.g. Authorization): ' >&2
    IFS= read -r header || { tui_resume; return 0; }
    printf '  Scope to one sandbox name (leave empty for global): ' >&2
    IFS= read -r scope_name || { tui_resume; return 0; }
    local args=(--host "$host" --env "$env_name")
    [[ -z $header ]] || args+=(--header "$header")
    [[ -z $scope_name ]] || args+=(--sandbox "$scope_name")
    printf '  Secret source: [1] Prompt for value (default)  [2] --ref  [3] --command\n' >&2
    printf '  Choice [1]: ' >&2
    IFS= read -r src_mode || { tui_resume; return 0; }
    src_mode=${src_mode:-1}
    case $src_mode in
        1) sbx secret set-custom "${args[@]}" || true ;;
        2)
            printf '  Reference: ' >&2
            IFS= read -r ref || { tui_resume; return 0; }
            [[ -z $ref ]] || sbx secret set-custom "${args[@]}" --ref "$ref" || true ;;
        3)
            printf '  Command: ' >&2
            IFS= read -r cmd || { tui_resume; return 0; }
            [[ -z $cmd ]] || sbx secret set-custom "${args[@]}" --command "$cmd" || true ;;
    esac
    tui_pause
    tui_resume
}

setup_remove_secret_tui() {
    local service scope_name yn
    tui_suspend
    printf '\n  %sRemove a secret%s\n\n' "$style_bold" "$style_reset" >&2
    sbx secret ls || true
    printf '\n  Service name to remove (empty to cancel): ' >&2
    IFS= read -r service || { tui_resume; return 0; }
    service=${service//[[:space:]]/}
    [[ -n $service ]] || { tui_resume; return 0; }
    printf '  Sandbox name (leave empty for global): ' >&2
    IFS= read -r scope_name || { tui_resume; return 0; }
    printf '  Remove secret "%s"? [y/N]: ' "$service" >&2
    IFS= read -r yn || yn=''
    case $yn in
        y|Y|yes|YES|Yes)
            if [[ -n $scope_name ]]; then
                sbx secret rm "$service" --sandbox "$scope_name" || true
            else
                sbx secret rm "$service" || true
            fi
            tui_pause ;;
    esac
    tui_resume
}

# MCP server manager (wraps sbx mcp ls/add/auth/inspect/rm + default picker).
setup_mcp_menu() {
    while :; do
        tui_pick_list "sbxw  ·  MCP servers" "Default: $SBXW_MCP_SERVERS" "" -- \
            "ls|View registered MCP servers|Run sbx mcp ls to check status and auth" \
            "defaults|Choose default MCP servers|Pick which servers load on every launch" \
            "add_remote|Register remote MCP server (--url)|Connect an HTTP/OAuth MCP endpoint or registry URL" \
            "add_local|Register local stdio MCP server (--command)|Run a trusted local executable on the host" \
            "auth|Authorize an MCP server|Complete OAuth sign-in with sbx mcp auth" \
            "inspect|Inspect an MCP server|Show endpoint, headers, and auth details" \
            "rm|Remove an MCP server|Unregister a server with sbx mcp rm" \
            "back|Back|Return to Settings & Setup" || return 0
        case $picked_value in
            ls)
                tui_suspend
                printf '\n  %sRegistered MCP servers (sbx mcp ls)%s\n\n' "$style_bold" "$style_reset" >&2
                sbx mcp ls || true
                tui_pause
                tui_resume ;;
            defaults)
                if pick_mcp_servers "sbxw  ·  Default MCP servers" "$SBXW_MCP_SERVERS" 0; then
                    SBXW_MCP_SERVERS=$picked_mcp_servers
                    if [[ $SBXW_MCP_SERVERS == none ]]; then
                        mcp_servers=()
                    else
                        read -r -a mcp_servers <<<"$SBXW_MCP_SERVERS"
                    fi
                    save_setting SBXW_MCP_SERVERS "$SBXW_MCP_SERVERS"
                fi ;;
            add_remote)
                setup_mcp_add_remote_tui ;;
            add_local)
                setup_mcp_add_local_tui ;;
            auth)
                if tui_prompt_line "Authorize MCP server" "Server name" "" "Runs: sbx mcp auth NAME"; then
                    [[ -z $prompt_value ]] || {
                        tui_suspend
                        sbx mcp auth "$prompt_value" || true
                        tui_pause
                        tui_resume
                    }
                fi ;;
            inspect)
                if tui_prompt_line "Inspect MCP server" "Server name" "" "Runs: sbx mcp inspect NAME"; then
                    [[ -z $prompt_value ]] || {
                        tui_suspend
                        sbx mcp inspect "$prompt_value" || true
                        tui_pause
                        tui_resume
                    }
                fi ;;
            rm)
                setup_mcp_rm_tui ;;
            back) return 0 ;;
        esac
    done
}

setup_mcp_add_remote_tui() {
    local srv url header
    tui_suspend
    printf '\n  %sRegister remote MCP server (sbx mcp add --url)%s\n\n' "$style_bold" "$style_reset" >&2
    printf '  Server name (e.g. notion, exa): ' >&2
    IFS= read -r srv || { tui_resume; return 0; }
    srv=${srv//[[:space:]]/}
    [[ -n $srv ]] || { tui_resume; return 0; }
    printf '  Endpoint or manifest URL: ' >&2
    IFS= read -r url || { tui_resume; return 0; }
    [[ -n $url ]] || { tui_resume; return 0; }
    printf '  Optional custom header (e.g. Authorization: Bearer ${api-key}, or empty): ' >&2
    IFS= read -r header || { tui_resume; return 0; }
    local args=(mcp add "$srv" --url "$url")
    [[ -z $header ]] || args+=(--header "$header")
    sbx "${args[@]}" || true
    if [[ $header == *'${'*'}'* ]]; then
        local ph=${header#*'${'}
        ph=${ph%%'}'*}
        printf '\n  %sStore the header secret now with "sbx secret set mcp:%s:%s"? [Y/n]: %s' \
            "$style_dim" "$srv" "$ph" "$style_reset" >&2
        local yn=''
        IFS= read -r yn || yn=''
        case $yn in
            n|N|no|NO|No) ;;
            *) sbx secret set "mcp:$srv:$ph" || true ;;
        esac
    fi
    tui_pause
    tui_resume
}

setup_mcp_add_local_tui() {
    local srv cmd cmd_args dir
    tui_suspend
    printf '\n  %sRegister local stdio MCP server (sbx mcp add --command)%s\n' "$style_bold" "$style_reset" >&2
    printf '  %sLocal servers run on the host; use only trusted executables.%s\n\n' "$style_dim" "$style_reset" >&2
    printf '  Server name (e.g. xcode, local-fs): ' >&2
    IFS= read -r srv || { tui_resume; return 0; }
    srv=${srv//[[:space:]]/}
    [[ -n $srv ]] || { tui_resume; return 0; }
    printf '  Command executable (e.g. npx, node): ' >&2
    IFS= read -r cmd || { tui_resume; return 0; }
    [[ -n $cmd ]] || { tui_resume; return 0; }
    printf '  Arguments (comma-separated for sbx --args, or empty): ' >&2
    IFS= read -r cmd_args || { tui_resume; return 0; }
    printf '  Working directory (optional): ' >&2
    IFS= read -r dir || { tui_resume; return 0; }
    local args=(mcp add "$srv" --command "$cmd")
    [[ -z $cmd_args ]] || args+=(--args "$cmd_args")
    [[ -z $dir ]] || args+=(--dir "$(expand_tilde "$dir")")
    sbx "${args[@]}" || true
    tui_pause
    tui_resume
}

setup_mcp_rm_tui() {
    local srv yn
    tui_suspend
    printf '\n  %sRemove an MCP server%s\n\n' "$style_bold" "$style_reset" >&2
    sbx mcp ls || true
    printf '\n  Server name to remove (empty to cancel): ' >&2
    IFS= read -r srv || { tui_resume; return 0; }
    srv=${srv//[[:space:]]/}
    [[ -n $srv ]] || { tui_resume; return 0; }
    printf '  Remove MCP server "%s"? [y/N]: ' "$srv" >&2
    IFS= read -r yn || yn=''
    case $yn in
        y|Y|yes|YES|Yes)
            sbx mcp rm "$srv" || true
            tui_pause ;;
    esac
    tui_resume
}
