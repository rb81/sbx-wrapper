# shellcheck shell=bash
# Guided New Sandbox creation wizard.
# On return 0: sets wizard_action ("run" or "created"), wizard_agent, wizard_name.
# On return 1: user cancelled.

wizard_rows=()

wizard_build_rows() {
    wizard_rows=(agent name workspace gitea)
    if [[ $wiz_agent == opencode ]]; then
        wizard_rows+=(model default_agent theme theme_mode)
    else
        wizard_rows+=(model copilot_tier)
    fi
    wizard_rows+=(instructions mcps create_run create_only cancel)
}

wizard_row_meta() {
    local k=$1
    wiz_label='' wiz_val='' wiz_hint='' wiz_kind='field'
    case $k in
        agent)
            wiz_label="Agent"
            if [[ $wiz_agent == opencode ]]; then
                wiz_val="OpenCode"
            else
                wiz_val="Copilot"
            fi
            wiz_hint="Locked at creation. Space or Enter switches between OpenCode and Copilot." ;;
        name)
            wiz_label="Name"
            wiz_val="${wiz_name:-(enter a name)}"
            wiz_hint="Unique across all agents. Lowercase letters, numbers, dots, or dashes." ;;
        workspace)
            wiz_label="Primary folder"
            if [[ -n $wiz_no_folder ]]; then
                wiz_val="(no host folder)"
            else
                wiz_val="$(short_path "$wiz_workspace")"
            fi
            wiz_hint="Locked at creation (recreate to change). Extra folders can be attached later." ;;
        gitea)
            wiz_label="Gitea kit"
            if [[ -n $wiz_gitea ]]; then
                wiz_val="${style_green}on${style_reset}  (${GITEA_HOST:-host not set})"
            else
                wiz_val="off"
            fi
            wiz_hint="Locked at creation. Adds git over HTTPS, Gitea API, and tea CLI." ;;
        model)
            wiz_label="Model"
            if [[ -n $wiz_model ]]; then
                wiz_val="$wiz_model"
            elif [[ $wiz_agent == opencode ]]; then
                wiz_val="(default: $SBXW_OPENCODE_MODEL)"
            else
                wiz_val="(default: $SBXW_COPILOT_MODEL)"
            fi
            wiz_hint="Saved for this sandbox. Leave empty to follow your global default." ;;
        default_agent)
            wiz_label="Default agent"
            wiz_val="${wiz_default_agent:-(default: ${SBXW_OPENCODE_DEFAULT_AGENT:-built-in})}"
            wiz_hint="OpenCode primary agent for new sessions (for example build or plan)." ;;
        theme)
            wiz_label="Theme"
            wiz_val="${wiz_theme:-(default: ${SBXW_OPENCODE_THEME:-built-in})}"
            wiz_hint="OpenCode TUI theme name via OPENCODE_CLI_CONFIG_CONTENT." ;;
        theme_mode)
            wiz_label="Theme mode"
            wiz_val="${wiz_theme_mode:-(default: ${SBXW_OPENCODE_THEME_MODE:-system})}"
            wiz_hint="OpenCode TUI color mode: system, dark, or light." ;;
        copilot_tier)
            wiz_label="Auto tier"
            wiz_val="${wiz_copilot_tier:-(default: $SBXW_COPILOT_TIER)}"
            wiz_hint="Copilot Auto tier: efficiency, balance, or intelligence." ;;
        instructions)
            wiz_label="Instructions"
            if [[ -n $wiz_instructions ]]; then
                wiz_val="${wiz_instructions_mode:-file} · $(short_path "$wiz_instructions")"
            else
                wiz_val="off"
            fi
            wiz_hint="Source folder for read-only AGENTS.md (source folder itself is never mounted)." ;;
        mcps)
            wiz_label="MCP servers"
            wiz_val="${wiz_mcps:-(default: $SBXW_MCP_SERVERS)}"
            wiz_hint="Registered sbx MCP servers loaded when this sandbox starts." ;;
        create_run)
            wiz_kind='action'
            wiz_label="Create & Run"
            wiz_hint="Create this sandbox, lock in its settings, and start the agent now." ;;
        create_only)
            wiz_kind='action'
            wiz_label="Create only"
            wiz_hint="Create this sandbox and lock in its settings, then return to the menu." ;;
        cancel)
            wiz_kind='action'
            wiz_label="Cancel"
            wiz_hint="Return to the sandbox menu without creating anything." ;;
    esac
}

wizard_draw() {
    local i k marker cur_hint='' in_actions=''
    tui_size
    tui_header "sbxw  ·  New sandbox" "$(short_path "$workspace")"
    printf '\n' >&2
    for ((i = 0; i < ${#wizard_rows[@]}; i++)); do
        k=${wizard_rows[i]}
        wizard_row_meta "$k"
        if [[ $wiz_kind == action && -z $in_actions ]]; then
            printf '\n' >&2
            in_actions=1
        fi
        marker='  '
        if ((i == wiz_sel)); then
            marker="${style_accent}› ${style_reset}"
            cur_hint=$wiz_hint
            if [[ $wiz_kind == action ]]; then
                printf '  %s%s%s%s\n' "$marker" "$style_bold" "$wiz_label" "$style_reset" >&2
            else
                printf '  %s%s%-16s%s %s\n' "$marker" "$style_bold" "$wiz_label" "$style_reset" "$wiz_val" >&2
            fi
        else
            if [[ $wiz_kind == action ]]; then
                printf '  %s%s\n' "$marker" "$wiz_label" >&2
            else
                printf '  %s%-16s %s%s%s\n' "$marker" "$wiz_label" "$style_dim" "$wiz_val" "$style_reset" >&2
            fi
        fi
    done
    tui_footer "$cur_hint" "↑/↓ move  ·  Space toggle  ·  Enter edit / confirm  ·  Esc cancel" "$wiz_msg"
}

wizard_do_create() {
    local target_action=$1
    if [[ -z $wiz_name ]] || ! valid_name "$wiz_name"; then
        wiz_msg="Choose a valid name (at least two letters or numbers; 'default' is reserved)."
        return 1
    fi
    if is_taken "$wiz_name"; then
        wiz_msg="Name '$wiz_name' is already taken. Choose another name."
        return 1
    fi
    if [[ -z $wiz_no_folder && ! -d $wiz_workspace ]]; then
        wiz_msg="Workspace folder does not exist: $wiz_workspace"
        return 1
    fi
    if [[ -n $wiz_gitea ]]; then
        if [[ -z ${GITEA_HOST:-} ]] || ! gitea_has_secret; then
            if ! gitea_setup_tui; then
                wiz_msg="Gitea setup cancelled."
                return 1
            fi
            if [[ -z ${GITEA_HOST:-} ]] || ! gitea_has_secret; then
                wiz_msg="Gitea needs both GITEA_HOST and a stored 'gitea' secret."
                return 1
            fi
        fi
    fi

    tui_suspend
    local kit_args=()
    if [[ -n $wiz_gitea ]]; then
        kit_args=(--kit "$gitea_kit" --kit-arg "gitea.host=$GITEA_HOST")
    fi
    printf '\n  Creating %s (%s)...\n' "$wiz_name" "$wiz_agent" >&2
    local ok=1
    if [[ -n $wiz_no_folder ]]; then
        sbx create --name "$wiz_name" ${kit_args[@]+"${kit_args[@]}"} "$wiz_agent" || ok=0
    else
        sbx create --name "$wiz_name" ${kit_args[@]+"${kit_args[@]}"} "$wiz_agent" "$wiz_workspace" || ok=0
    fi
    if ((ok == 0)); then
        printf '  %sCould not create %s.%s\n' "$style_red" "$wiz_name" "$style_reset" >&2
        tui_pause
        tui_resume
        return 1
    fi

    # Lock settings onto this sandbox.
    reset_sandbox_config_vars
    sbx_cfg_model=$wiz_model
    sbx_cfg_mcp_servers=$wiz_mcps
    sbx_cfg_instructions=$wiz_instructions
    sbx_cfg_instructions_mode=$wiz_instructions_mode
    if [[ $wiz_agent == opencode ]]; then
        sbx_cfg_default_agent=$wiz_default_agent
        sbx_cfg_theme=$wiz_theme
        sbx_cfg_theme_mode=$wiz_theme_mode
    else
        sbx_cfg_copilot_tier=$wiz_copilot_tier
    fi
    save_sandbox_config "$wiz_name"

    load_inventory
    wizard_action=$target_action
    wizard_agent=$wiz_agent
    wizard_name=$wiz_name
    if [[ $target_action == created ]]; then
        tui_resume
    fi
    return 0
}

new_sandbox_wizard() {
    local wiz_agent=opencode wiz_name='' wiz_workspace=$workspace wiz_no_folder=''
    local wiz_gitea=''
    local wiz_model='' wiz_default_agent='' wiz_theme='' wiz_theme_mode=''
    local wiz_copilot_tier='' wiz_instructions='' wiz_instructions_mode=''
    local wiz_mcps='' wiz_sel=0 wiz_msg='' key k base

    base=$(normalize_name "$(basename -- "$workspace")")
    if valid_name "$base"; then
        wiz_name=$(free_name "$base")
    fi

    tui_enter
    while :; do
        wizard_build_rows
        local count=${#wizard_rows[@]}
        ((wiz_sel >= count)) && wiz_sel=$((count - 1))
        ((wiz_sel < 0)) && wiz_sel=0
        wizard_draw
        wiz_msg=''
        read_key
        case $key in
            UP|k) wiz_sel=$(((wiz_sel + count - 1) % count)) ;;
            DOWN|j) wiz_sel=$(((wiz_sel + 1) % count)) ;;
            ESC|q|Q|EOF) return 1 ;;
            ' '|ENTER)
                k=${wizard_rows[wiz_sel]}
                case $k in
                    agent)
                        if [[ $wiz_agent == opencode ]]; then
                            wiz_agent=copilot
                        else
                            wiz_agent=opencode
                        fi ;;
                    name)
                        if tui_prompt_line "Sandbox name" "Name" "$wiz_name" \
                            "Normalized automatically, e.g. \"Project A\" becomes project-a."; then
                            local candidate
                            candidate=$(normalize_name "${prompt_value:-$wiz_name}")
                            if ! valid_name "$candidate"; then
                                wiz_msg="Use at least two letters or numbers; 'default' is reserved."
                            elif is_taken "$candidate"; then
                                wiz_msg="Name '$candidate' is already taken."
                            else
                                wiz_name=$candidate
                            fi
                        fi ;;
                    workspace)
                        if tui_pick_list "sbxw  ·  Primary folder" "Locked at creation" \
                            "${wiz_no_folder:+none}" -- \
                            "cwd|Current folder ($(short_path "$workspace"))|Mount the current directory read-write" \
                            "other|Choose another folder...|Enter any host directory path" \
                            "none|No host folder (mountless)|Files live inside the sandbox and are deleted on removal"; then
                            case $picked_value in
                                cwd) wiz_no_folder=''; wiz_workspace=$workspace ;;
                                none) wiz_no_folder=1 ;;
                                other)
                                    if tui_prompt_line "Primary workspace folder" "Folder path" "$(short_path "$wiz_workspace")"; then
                                        local expanded
                                        expanded=$(expand_tilde "${prompt_value:-$wiz_workspace}")
                                        if [[ -d $expanded && $expanded != *:* ]]; then
                                            wiz_workspace=$(cd -- "$expanded" && pwd -P)
                                            wiz_no_folder=''
                                        else
                                            wiz_msg="Not a valid folder: $expanded"
                                        fi
                                    fi ;;
                            esac
                        fi ;;
                    gitea)
                        if [[ -n $wiz_gitea ]]; then
                            wiz_gitea=''
                        else
                            wiz_gitea=1
                            if [[ -z ${GITEA_HOST:-} ]] || ! gitea_has_secret; then
                                gitea_setup_tui || true
                            fi
                        fi ;;
                    model)
                        if tui_prompt_line "Sandbox model" "Model (empty = use default)" "$wiz_model" \
                            "Locked to this sandbox. Leave empty to follow the global default."; then
                            if [[ -z $prompt_value ]]; then
                                wiz_model=''
                            elif valid_model_name "$prompt_value"; then
                                wiz_model=$prompt_value
                            else
                                wiz_msg="Invalid model name."
                            fi
                        fi ;;
                    default_agent)
                        if pick_opencode_agent "$wiz_default_agent" 1; then
                            wiz_default_agent=$picked_value
                        fi ;;
                    theme)
                        if pick_opencode_theme "$wiz_theme" 1; then
                            wiz_theme=$picked_value
                        fi ;;
                    theme_mode)
                        if pick_opencode_theme_mode "$wiz_theme_mode" 1; then
                            wiz_theme_mode=$picked_value
                        fi ;;
                    copilot_tier)
                        if pick_copilot_tier "$wiz_copilot_tier" 1; then
                            wiz_copilot_tier=$picked_value
                        fi ;;
                    instructions)
                        local fallback=$wiz_workspace
                        [[ -z $wiz_no_folder ]] || fallback=$workspace
                        if configure_instructions_tui "$wiz_instructions" "$wiz_instructions_mode" "$fallback"; then
                            wiz_instructions=$picked_instructions_path
                            wiz_instructions_mode=$picked_instructions_mode
                        fi ;;
                    mcps)
                        if pick_mcp_servers "sbxw  ·  Sandbox MCP servers" "$wiz_mcps" 1; then
                            wiz_mcps=$picked_mcp_servers
                        fi ;;
                    create_run)
                        wizard_do_create run && return 0 ;;
                    create_only)
                        wizard_do_create created && return 0 ;;
                    cancel)
                        return 1 ;;
                esac
                ;;
        esac
    done
}
