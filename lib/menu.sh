# shellcheck shell=bash
# Unified TUI: Home hub (sandbox list + actions), Sandbox action sheet,
# Edit sandbox settings, and Attached folders manager.

# Fills the sandbox arrays from the inventory, one entry per sandbox.
build_rows() {
    local n a s f p u h
    names=() agents=() states=() folders=() used=() haystack=() gitea_states=() summaries=()
    while IFS=$'\t' read -r n a s f p u h; do
        if [[ $p != - && ! -e $p ]]; then
            f="$f (missing)"
        fi
        names+=("$n")
        agents+=("$a")
        states+=("$s")
        folders+=("$f")
        used+=("$u")
        haystack+=("$h")
        gitea_states+=("")
        summaries+=("$(sandbox_config_summary "$n")")
    done < <(jq -r '.[] | (.workspaces // []) as $w
        | (if ($w | length) == 0 then "(no folder)" elif ($w | length) == 1 then $w[0]
            else $w[0] + " +" + (($w | length) - 1 | tostring) end) as $f
        | [.name, .agent, (.status // "unknown"), $f,
            (if ($w | length) == 0 then "-" else $w[0] end),
            (if (.last_used_at // "") == "" then "-" else (.last_used_at[0:16] | sub("T"; " ")) end),
            ((.name + " " + .agent + " " + $f) | ascii_downcase)] | @tsv' <<<"$inventory")
}

# Sets view to the indexes of the sandboxes that match filter.
apply_filter() {
    local i needle
    needle=$(printf '%s' "$filter" | tr '[:upper:]' '[:lower:]')
    view=()
    for ((i = 0; i < ${#names[@]}; i++)); do
        if [[ -z $needle || ${haystack[i]} == *"$needle"* ]]; then
            view+=("$i")
        fi
    done
}

# Formats a single-character state indicator.
state_dot() {
    case $1 in
        running) printf '%s●%s' "$style_green" "$style_reset" ;;
        stopped) printf '%s○%s' "$style_dim" "$style_reset" ;;
        *) printf '%s◌%s' "$style_yellow" "$style_reset" ;;
    esac
}

# Deletes one sandbox after the caller has confirmed. Returns 0 when deleted,
# 1 when it was not deleted.
delete_sandbox() {
    local idx=$1 sname typed err had_folder=''
    sname=${names[idx]}
    if [[ ${folders[idx]} == "(no folder)" ]]; then
        tui_suspend
        printf '\n  %s%s has no host folder, so its files will be permanently lost.%s\n' \
            "$style_red" "$sname" "$style_reset" >&2
        printf '  Type %s to delete it: ' "$sname" >&2
        IFS= read -r typed || typed=''
        tui_resume
        if [[ $typed != "$sname" ]]; then
            msg="Nothing was deleted."
            return 1
        fi
    else
        had_folder=1
    fi
    if ! err=$(sbx rm --force "$sname" 2>&1 >/dev/null); then
        msg="Could not delete $sname: $(printf '%s' "$err" | tail -n 1)"
        return 1
    fi
    delete_sandbox_config "$sname"
    load_inventory
    build_rows
    apply_filter
    msg="Deleted $sname."
    [[ -z $had_folder ]] || msg="Deleted $sname. Its host folder was kept."
    return 0
}

# Interactive folder attachment manager for sandbox $1.
folders_menu() {
    local sname=$1 sel=0 key fmsg=''
    primary=$(primary_folder "$sname")
    tui_suspend
    printf '\n  Reading folders for %s (starts sandbox if stopped)...\n' "$sname" >&2
    local ok=1
    read_record "$sname" || ok=0
    tui_resume
    if ((ok == 0)); then
        return 1
    fi

    while :; do
        local paths=() modes=() lifetimes=() p m l
        while IFS=$'\t' read -r p m l; do
            [[ -n $p ]] || continue
            paths+=("$p"); modes+=("$m"); lifetimes+=("$l")
        done < <(jq -r '.attachments[] | [.path, .mode, .lifetime] | @tsv' <<<"$record")

        # Selectable items: attached folders, then "Attach a folder", then "Back".
        local att_count=${#paths[@]}
        local total=$((att_count + 2))
        ((sel >= total)) && sel=$((total - 1))
        ((sel < 0)) && sel=0

        tui_size
        tui_header "sbxw  ·  Folders: $sname" "Attached mounts"
        printf '\n  %sPrimary folder (locked at creation)%s\n' "$style_dim" "$style_reset" >&2
        if [[ -n $primary ]]; then
            printf '    %s  %s(rw · primary)%s\n' "$(short_path "$primary")" "$style_dim" "$style_reset" >&2
        else
            printf '    %s(no host folder)%s\n' "$style_dim" "$style_reset" >&2
        fi
        printf '\n  %sAttached folders%s\n' "$style_dim" "$style_reset" >&2
        local i marker cur_hint=''
        if ((att_count == 0)); then
            printf '    %sNone attached yet.%s\n' "$style_dim" "$style_reset" >&2
        else
            for ((i = 0; i < att_count; i++)); do
                marker='  '
                if ((i == sel)); then
                    marker="${style_accent}› ${style_reset}"
                    cur_hint="Press d or Enter to detach this folder."
                    printf '  %s%s%s%s  %s(%s · %s)%s\n' "$marker" "$style_bold" \
                        "$(short_path "${paths[i]}")" "$style_reset" \
                        "$style_dim" "${modes[i]}" "${lifetimes[i]}" "$style_reset" >&2
                else
                    printf '  %s%s  %s(%s · %s)%s\n' "$marker" \
                        "$(short_path "${paths[i]}")" \
                        "$style_dim" "${modes[i]}" "${lifetimes[i]}" "$style_reset" >&2
                fi
            done
        fi
        printf '\n' >&2
        local attach_idx=$att_count back_idx=$((att_count + 1))
        if ((sel == attach_idx)); then
            cur_hint="Mount another host folder into this sandbox (read-write or read-only)."
            printf '  %s› %s%s+ Attach a folder%s\n' "$style_accent" "$style_reset" "$style_bold" "$style_reset" >&2
        else
            printf '    + Attach a folder\n' >&2
        fi
        if ((sel == back_idx)); then
            cur_hint="Return to the previous menu."
            printf '  %s› %s%sBack%s\n' "$style_accent" "$style_reset" "$style_bold" "$style_reset" >&2
        else
            printf '    Back\n' >&2
        fi
        tui_footer "$cur_hint" "↑/↓ move  ·  Enter select  ·  d detach  ·  Esc back" "$fmsg"
        fmsg=''
        read_key
        case $key in
            UP|k) sel=$(((sel + total - 1) % total)) ;;
            DOWN|j) sel=$(((sel + 1) % total)) ;;
            ESC|q|Q|EOF) return 0 ;;
            d|D)
                if ((sel < att_count)); then
                    local target=${paths[sel]}
                    tui_suspend
                    printf '\n  Detach %s from %s? [y/N]: ' "$target" "$sname" >&2
                    local yn=''
                    IFS= read -r yn || yn=''
                    if [[ $yn =~ ^[yY](es|ES)?$ ]]; then
                        detach_folder "$sname" "$target" || true
                        fmsg="Detached $(short_path "$target")."
                    fi
                    tui_resume
                fi ;;
            ENTER|' ')
                if ((sel < att_count)); then
                    local target=${paths[sel]}
                    tui_suspend
                    printf '\n  Detach %s from %s? [y/N]: ' "$target" "$sname" >&2
                    local yn=''
                    IFS= read -r yn || yn=''
                    if [[ $yn =~ ^[yY](es|ES)?$ ]]; then
                        detach_folder "$sname" "$target" || true
                        fmsg="Detached $(short_path "$target")."
                    fi
                    tui_resume
                elif ((sel == attach_idx)); then
                    if tui_prompt_line "Attach folder to $sname" "Host folder path" "" \
                        "Mounted at the same path inside the sandbox."; then
                        local expanded
                        expanded=$(expand_tilde "$prompt_value")
                        if [[ -z $expanded || $expanded == *:* || ! -d $expanded ]]; then
                            fmsg="Not a valid folder: $expanded"
                        else
                            local abs
                            abs=$(cd -- "$expanded" && pwd -P)
                            if tui_pick_list "sbxw  ·  Mount mode" "$(short_path "$abs")" "rw" -- \
                                "rw|Read-write (rw)|Agent can read and modify files in this folder" \
                                "ro|Read-only (ro)|Agent can read files but writes are blocked"; then
                                tui_suspend
                                attach_folder "$sname" "$abs" "$picked_value" always || true
                                tui_resume
                                fmsg="Attached $(short_path "$abs") ($picked_value)."
                            fi
                        fi
                    fi
                else
                    return 0
                fi ;;
        esac
    done
}

# Edit locked settings for an existing sandbox.
# Args: NAME AGENT PRIMARY_FOLDER GITEA_STATE
# Returns 0 when user backs out, 10 when user presses r / "Run this sandbox".
edit_sandbox_menu() {
    local sname=$1 sagent=$2 sfolder=$3 sgitea=$4
    local sel=0 emsg='' key rows=()
    load_sandbox_config "$sname"

    if [[ $sagent == opencode ]]; then
        rows=(model default_agent theme theme_mode mcps instructions folders run back)
    else
        rows=(model copilot_tier mcps instructions folders run back)
    fi
    local count=${#rows[@]}

    tui_enter
    while :; do
        tui_size
        tui_header "sbxw  ·  Edit: $sname" "$sagent"
        printf '\n  %sLocked at creation (recreate sandbox to change)%s\n' "$style_dim" "$style_reset" >&2
        printf '    %sPrimary folder%s  %s   %s·  Gitea:%s %s\n\n' \
            "$style_dim" "$style_reset" "$(short_path "$sfolder")" \
            "$style_dim" "$style_reset" "${sgitea:-unknown}" >&2

        local i k label val hint cur_hint='' marker in_actions=''
        for ((i = 0; i < count; i++)); do
            k=${rows[i]}
            val=''
            case $k in
                model)
                    label="Model"
                    if [[ -n $sbx_cfg_model ]]; then
                        val="$sbx_cfg_model"
                    elif [[ $sagent == opencode ]]; then
                        val="(default: $SBXW_OPENCODE_MODEL)"
                    else
                        val="(default: $SBXW_COPILOT_MODEL)"
                    fi
                    hint="Locked to this sandbox. Leave empty to follow the global default." ;;
                default_agent)
                    label="Default agent"
                    val="${sbx_cfg_default_agent:-(default: ${SBXW_OPENCODE_DEFAULT_AGENT:-built-in})}"
                    hint="OpenCode primary agent for new sessions (for example build or plan)." ;;
                theme)
                    label="Theme"
                    val="${sbx_cfg_theme:-(default: ${SBXW_OPENCODE_THEME:-built-in})}"
                    hint="OpenCode TUI theme name via OPENCODE_CLI_CONFIG_CONTENT." ;;
                theme_mode)
                    label="Theme mode"
                    val="${sbx_cfg_theme_mode:-(default: ${SBXW_OPENCODE_THEME_MODE:-system})}"
                    hint="OpenCode TUI color mode: system, dark, or light." ;;
                copilot_tier)
                    label="Auto tier"
                    val="${sbx_cfg_copilot_tier:-(default: $SBXW_COPILOT_TIER)}"
                    hint="Copilot Auto tier: efficiency, balance, or intelligence." ;;
                mcps)
                    label="MCP servers"
                    val="${sbx_cfg_mcp_servers:-(default: $SBXW_MCP_SERVERS)}"
                    hint="MCP servers loaded when this sandbox launches." ;;
                instructions)
                    label="Instructions"
                    if [[ -n $sbx_cfg_instructions ]]; then
                        val="${sbx_cfg_instructions_mode:-file} · $(short_path "$sbx_cfg_instructions")"
                    else
                        val="off"
                    fi
                    hint="Source folder for read-only AGENTS.md (regenerated on every launch)." ;;
                folders)
                    label="Attached folders"
                    val="Manage mounts →"
                    hint="View, attach, or detach extra folders (starts sandbox if stopped)." ;;
                run)
                    label="Run $sname"
                    hint="Save and launch this sandbox now." ;;
                back)
                    label="Back"
                    hint="Return to the sandbox menu." ;;
            esac
            if [[ ( $k == run || $k == back ) && -z $in_actions ]]; then
                printf '\n' >&2
                in_actions=1
            fi
            marker='  '
            if ((i == sel)); then
                marker="${style_accent}› ${style_reset}"
                cur_hint=$hint
                if [[ -n $in_actions ]]; then
                    printf '  %s%s%s%s\n' "$marker" "$style_bold" "$label" "$style_reset" >&2
                else
                    printf '  %s%s%-18s%s %s\n' "$marker" "$style_bold" "$label" "$style_reset" "$val" >&2
                fi
            else
                if [[ -n $in_actions ]]; then
                    printf '  %s%s\n' "$marker" "$label" >&2
                else
                    printf '  %s%-18s %s%s%s\n' "$marker" "$label" "$style_dim" "$val" "$style_reset" >&2
                fi
            fi
        done
        tui_footer "$cur_hint" "↑/↓ move  ·  Enter edit  ·  r run  ·  Esc back" "$emsg"
        emsg=''
        read_key
        case $key in
            UP|k) sel=$(((sel + count - 1) % count)) ;;
            DOWN|j) sel=$(((sel + 1) % count)) ;;
            r|R) return 10 ;;
            ESC|q|Q|EOF) return 0 ;;
            ENTER|' ')
                k=${rows[sel]}
                case $k in
                    model)
                        if tui_prompt_line "Model for $sname" "Model (empty = use global default)" "$sbx_cfg_model"; then
                            if [[ -z $prompt_value ]]; then
                                sbx_cfg_model=''
                                save_sandbox_config "$sname"
                                emsg="Reset model to global default."
                            elif valid_model_name "$prompt_value"; then
                                sbx_cfg_model=$prompt_value
                                save_sandbox_config "$sname"
                                emsg="Saved model: $prompt_value."
                            else
                                emsg="Invalid model name."
                            fi
                        fi ;;
                    default_agent)
                        if pick_opencode_agent "$sbx_cfg_default_agent" 1; then
                            sbx_cfg_default_agent=$picked_value
                            save_sandbox_config "$sname"
                            emsg="Saved default agent."
                        fi ;;
                    theme)
                        if pick_opencode_theme "$sbx_cfg_theme" 1; then
                            sbx_cfg_theme=$picked_value
                            save_sandbox_config "$sname"
                            emsg="Saved theme."
                        fi ;;
                    theme_mode)
                        if pick_opencode_theme_mode "$sbx_cfg_theme_mode" 1; then
                            sbx_cfg_theme_mode=$picked_value
                            save_sandbox_config "$sname"
                            emsg="Saved theme mode."
                        fi ;;
                    copilot_tier)
                        if pick_copilot_tier "$sbx_cfg_copilot_tier" 1; then
                            sbx_cfg_copilot_tier=$picked_value
                            save_sandbox_config "$sname"
                            emsg="Saved Auto tier."
                        fi ;;
                    mcps)
                        if pick_mcp_servers "sbxw  ·  MCP servers: $sname" "$sbx_cfg_mcp_servers" 1; then
                            sbx_cfg_mcp_servers=$picked_mcp_servers
                            save_sandbox_config "$sname"
                            emsg="Saved MCP servers."
                        fi ;;
                    instructions)
                        local fallback=$sfolder
                        [[ $fallback != "(no folder)" && -d $fallback ]] || fallback=$workspace
                        if configure_instructions_tui "$sbx_cfg_instructions" "$sbx_cfg_instructions_mode" "$fallback"; then
                            sbx_cfg_instructions=$picked_instructions_path
                            sbx_cfg_instructions_mode=$picked_instructions_mode
                            save_sandbox_config "$sname"
                            emsg="Saved instructions setting."
                        fi ;;
                    folders)
                        folders_menu "$sname" || emsg="Could not read folders for $sname." ;;
                    run)
                        return 10 ;;
                    back)
                        return 0 ;;
                esac
                ;;
        esac
    done
}

# Sandbox action sheet shown when pressing Enter on a sandbox in the Home hub.
# Args: IDX (index into names[]/agents[]/...)
# Sets action_choice: run | edit | folders | delete | back
sandbox_actions_menu() {
    local idx=$1
    local sname=${names[idx]} sagent=${agents[idx]} sstate=${states[idx]}
    local sfolder=${folders[idx]} sgitea=${gitea_states[idx]:-unknown}
    local ssum=${summaries[idx]}
    local items=(
        "run|Run|Start and attach to $sname ($sagent)"
        "edit|Edit settings|Modify locked settings, AGENTS.md, or MCP servers"
        "folders|Manage folders|View, attach, or detach extra folders (starts sandbox if stopped)"
        "delete|Delete|Permanently remove $sname (host folder is kept)"
        "back|Back|Return to the sandbox list"
    )
    local sel=0 count=${#items[@]} i entry val label hint cur_hint='' marker key
    tui_enter
    while :; do
        tui_size
        tui_header "sbxw  ·  $sname" "$sagent · $sstate"
        printf '\n  %sPrimary folder%s  %s\n' "$style_dim" "$style_reset" "$(short_path "$sfolder")" >&2
        printf '  %sGitea kit     %s  %s\n' "$style_dim" "$style_reset" "$sgitea" >&2
        if [[ -n $ssum ]]; then
            printf '  %sSettings      %s  %s\n' "$style_dim" "$style_reset" "$ssum" >&2
        fi
        printf '\n' >&2
        for ((i = 0; i < count; i++)); do
            entry=${items[i]}
            val=${entry%%|*}
            entry=${entry#*|}
            label=${entry%%|*}
            hint=${entry#*|}
            marker='  '
            if ((i == sel)); then
                marker="${style_accent}› ${style_reset}"
                cur_hint=$hint
                printf '  %s%s%s%s\n' "$marker" "$style_bold" "$label" "$style_reset" >&2
            else
                printf '  %s%s\n' "$marker" "$label" >&2
            fi
        done
        tui_footer "$cur_hint" "↑/↓ move  ·  Enter select  ·  r run  ·  e edit  ·  Esc back"
        read_key
        case $key in
            UP|k) sel=$(((sel + count - 1) % count)) ;;
            DOWN|j) sel=$(((sel + 1) % count)) ;;
            r|R) action_choice=run; return 0 ;;
            e|E) action_choice=edit; return 0 ;;
            ENTER|' ') action_choice=${items[sel]%%|*}; return 0 ;;
            ESC|q|Q|EOF) action_choice=back; return 0 ;;
        esac
    done
}

# Draws the Home hub screen. Uses browse_hub variables.
draw_hub() {
    local i idx line name_part agent_part state_part used_part folder_part folder_w
    local w=$((tui_cols - 4))
    ((w < 20)) && w=20
    folder_w=$((tui_cols - 64))
    ((folder_w < 10)) && folder_w=10

    local subtitle
    subtitle=$(short_path "$workspace")
    if [[ -n $filter || -n $filtering ]]; then
        tui_header "sbxw  ·  filter: ${filter}${filtering:+_} (${#view[@]}/${#names[@]})" "$subtitle"
    else
        tui_header "sbxw" "$subtitle"
    fi

    if ((${#names[@]} == 0)); then
        printf '\n  %sNo sandboxes yet.%s\n' "$style_dim" "$style_reset" >&2
        printf '  %sSelect "+ New sandbox" below to create one.%s\n' "$style_dim" "$style_reset" >&2
    else
        printf '  %s    %-20s %-9s %-9s %-16s %s%s\n' \
            "$style_dim" NAME AGENT STATE 'LAST USED' FOLDER "$style_reset" >&2
        for ((i = top; i < top + page; i++)); do
            if ((i < ${#view[@]})); then
                idx=${view[i]}
                clip 20 "${names[idx]}"; name_part=$fitted
                clip 9 "${agents[idx]}"; agent_part=$fitted
                clip 9 "${states[idx]}"; state_part=$fitted
                clip 16 "${used[idx]}"; used_part=$fitted
                clip_tail "$folder_w" "$(short_path "${folders[idx]}")"; folder_part=$fitted
                local dot
                dot=$(state_dot "${states[idx]}")
                if ((i == sel)); then
                    printf '  %s›%s %s %s%-20s%s %-9s %-9s %-16s %s\n' \
                        "$style_accent" "$style_reset" "$dot" \
                        "$style_bold" "$name_part" "$style_reset" \
                        "$agent_part" "$state_part" "$used_part" "$folder_part" >&2
                else
                    printf '    %s %-20s %s%-9s %-9s %-16s %s%s\n' \
                        "$dot" "$name_part" "$style_dim" \
                        "$agent_part" "$state_part" "$used_part" "$folder_part" "$style_reset" >&2
                fi
            elif ((i == 0)); then
                printf '    %sNo sandboxes match the filter.%s\n' "$style_dim" "$style_reset" >&2
            fi
        done
    fi

    printf '\n' >&2
    local new_idx=${#view[@]} setup_idx=$((${#view[@]} + 1))
    if ((sel == new_idx)); then
        printf '  %s›%s %s+ New sandbox%s\n' "$style_accent" "$style_reset" "$style_bold" "$style_reset" >&2
    else
        printf '    + New sandbox\n' >&2
    fi
    if ((sel == setup_idx)); then
        printf '  %s›%s %sSettings & Setup%s\n' "$style_accent" "$style_reset" "$style_bold" "$style_reset" >&2
    else
        printf '    Settings & Setup\n' >&2
    fi

    local hint=''
    if ((sel < ${#view[@]})); then
        idx=${view[sel]}
        hint="$(short_path "${folders[idx]}")  ·  Gitea: ${gitea_states[idx]:-unknown}"
        [[ -z ${summaries[idx]} ]] || hint="$hint  ·  ${summaries[idx]}"
    elif ((sel == new_idx)); then
        hint="Create a new OpenCode or Copilot sandbox with guided options"
    else
        hint="Configure defaults, secrets (API keys & Gitea), and MCP servers"
    fi

    local keys_line
    if [[ -n $filtering ]]; then
        keys_line="Type to filter  ·  Enter keep  ·  Esc clear  ·  ↑/↓ move"
    else
        keys_line="↑/↓ move · Enter open · r run · e edit · n new · s setup · / find · d del · q quit"
    fi
    tui_footer "$hint" "$keys_line" "$msg"
}

# Moves sel within the Home hub items (sandboxes + 2 action items).
move_hub_selection() {
    local total=$((count + 2))
    case $1 in
        UP) sel=$(((sel + total - 1) % total)) ;;
        DOWN) sel=$(((sel + 1) % total)) ;;
        PGUP) sel=$((sel - page)); ((sel < 0)) && sel=0 ;;
        PGDN) sel=$((sel + page)); ((sel >= total)) && sel=$((total - 1)) ;;
        HOME) sel=0 ;;
        END) sel=$((total - 1)) ;;
    esac
}

# Full-screen unified sbxw hub.
# Returns 0 with chosen_agent and chosen_name set when a sandbox should be launched.
# Returns 1 when the user quits.
browse_hub() {
    local sel=0 top=0 page=1 count=0 idx total
    local filter='' filtering='' msg='' key
    tui_enter
    apply_filter
    while :; do
        tui_size
        count=${#view[@]}
        total=$((count + 2))
        page=$((tui_rows - 12))
        ((page < 1)) && page=1
        ((count > 0 && page > count)) && page=$count
        ((sel >= total)) && sel=$((total - 1))
        ((sel < 0)) && sel=0
        if ((count > 0 && sel < count)); then
            ((sel < top)) && top=$sel
            ((sel >= top + page)) && top=$((sel - page + 1))
            ((top > count - page)) && top=$((count - page))
            ((top < 0)) && top=0
            idx=${view[sel]}
            [[ -n ${gitea_states[idx]} ]] || gitea_states[idx]=$(gitea_kit_state "${names[idx]}")
        else
            ((top > count - page)) && top=$((count - page))
            ((top < 0)) && top=0
        fi

        draw_hub
        read_key
        msg=''
        if [[ $key == EOF ]]; then
            tui_leave
            return 1
        fi
        if [[ -n $filtering ]]; then
            case $key in
                ENTER) filtering='' ;;
                ESC) filter=''; filtering=''; apply_filter; sel=0; top=0 ;;
                BACKSPACE) filter=${filter%?}; apply_filter; sel=0; top=0 ;;
                UP|DOWN|PGUP|PGDN|HOME|END) move_hub_selection "$key" ;;
                IGNORE) ;;
                *)
                    if [[ $key == [[:print:]] ]]; then
                        filter+=$key
                        apply_filter
                        sel=0
                        top=0
                    fi ;;
            esac
            continue
        fi

        local new_idx=$count setup_idx=$((count + 1))
        case $key in
            UP|DOWN|PGUP|PGDN|HOME|END) move_hub_selection "$key" ;;
            k) move_hub_selection UP ;;
            j) move_hub_selection DOWN ;;
            /) filtering=1 ;;
            n|N)
                if new_sandbox_wizard; then
                    build_rows
                    apply_filter
                    if [[ $wizard_action == run ]]; then
                        chosen_agent=$wizard_agent
                        chosen_name=$wizard_name
                        tui_leave
                        return 0
                    fi
                    msg="Created $wizard_name."
                fi ;;
            s|S)
                setup_hub_menu
                build_rows
                apply_filter ;;
            r|R)
                if ((sel < count)); then
                    idx=${view[sel]}
                    chosen_agent=${agents[idx]}
                    chosen_name=${names[idx]}
                    tui_leave
                    return 0
                fi ;;
            e|E)
                if ((sel < count)); then
                    idx=${view[sel]}
                    local edit_rc=0
                    edit_sandbox_menu "${names[idx]}" "${agents[idx]}" "${folders[idx]}" "${gitea_states[idx]:-unknown}" || edit_rc=$?
                    summaries[idx]=$(sandbox_config_summary "${names[idx]}")
                    if ((edit_rc == 10)); then
                        chosen_agent=${agents[idx]}
                        chosen_name=${names[idx]}
                        tui_leave
                        return 0
                    fi
                fi ;;
            ENTER|' ')
                if ((sel == new_idx)); then
                    if new_sandbox_wizard; then
                        build_rows
                        apply_filter
                        if [[ $wizard_action == run ]]; then
                            chosen_agent=$wizard_agent
                            chosen_name=$wizard_name
                            tui_leave
                            return 0
                        fi
                        msg="Created $wizard_name."
                    fi
                elif ((sel == setup_idx)); then
                    setup_hub_menu
                    build_rows
                    apply_filter
                elif ((sel < count)); then
                    idx=${view[sel]}
                    sandbox_actions_menu "$idx"
                    case $action_choice in
                        run)
                            chosen_agent=${agents[idx]}
                            chosen_name=${names[idx]}
                            tui_leave
                            return 0 ;;
                        edit)
                            local edit_rc=0
                            edit_sandbox_menu "${names[idx]}" "${agents[idx]}" "${folders[idx]}" "${gitea_states[idx]:-unknown}" || edit_rc=$?
                            summaries[idx]=$(sandbox_config_summary "${names[idx]}")
                            if ((edit_rc == 10)); then
                                chosen_agent=${agents[idx]}
                                chosen_name=${names[idx]}
                                tui_leave
                                return 0
                            fi ;;
                        folders)
                            folders_menu "${names[idx]}" || msg="Could not read folders for ${names[idx]}." ;;
                        delete)
                            msg="Delete ${names[idx]}? Press y to continue, any other key to cancel."
                            draw_hub
                            read_key
                            if [[ $key == [yY] ]]; then
                                delete_sandbox "$idx" || true
                            else
                                msg="Nothing was deleted."
                            fi ;;
                    esac
                fi ;;
            d|D)
                if ((sel < count)); then
                    idx=${view[sel]}
                    msg="Delete ${names[idx]}? Press y to continue, any other key to cancel."
                    draw_hub
                    read_key
                    if [[ $key == [yY] ]]; then
                        delete_sandbox "$idx" || true
                    else
                        msg="Nothing was deleted."
                    fi
                fi ;;
            ESC)
                if [[ -n $filter ]]; then
                    filter=''; apply_filter; sel=0; top=0
                else
                    tui_leave
                    return 1
                fi ;;
            q|Q)
                tui_leave
                return 1 ;;
        esac
    done
}
