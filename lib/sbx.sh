# shellcheck shell=bash
load_inventory() {
    inventory=$(sbx ls --json)
    if ! jq -e '
        type == "array" and all(.[];
            (.name | type == "string") and
            (.agent | type == "string") and
            ((.workspaces // []) | type == "array" and all(.[]; type == "string"))
        )
    ' <<<"$inventory" >/dev/null; then
        die "Unexpected sbx ls --json format; expected the sbx 0.48+ sandbox array."
    fi
}

# Checks that the existing sandbox $name can be opened with this agent and the
# options given, and sets primary to its primary folder.
open_existing_sandbox() {
    local existing_agent
    existing_agent=$(jq -r --arg name "$name" \
        'first(.[] | select(.name == $name) | .agent)' <<<"$inventory")
    [[ $existing_agent == "$agent" ]] ||
        die "'$name' uses $existing_agent, not $agent. Run: sbxw $existing_agent $name"
    if [[ -n $use_gitea ]]; then
        case $(gitea_kit_state "$name") in
            on) ;;
            off) die "'$name' was created without Gitea. Gitea can only be added when a sandbox is created: run sbx rm $name, then sbxw $agent $name --gitea." ;;
            *) die "Could not read the kits of '$name'." ;;
        esac
    fi
    primary=$(primary_folder "$name")
}

create_sandbox() {
    local kit_args=()
    if [[ -n $use_gitea ]]; then
        prepare_gitea
        kit_args=(--kit "$gitea_kit" --kit-arg "gitea.host=$GITEA_HOST")
    fi
    printf 'Creating %s\n' "$name" >&2
    if [[ -n $no_folder ]]; then
        sbx create --name "$name" ${kit_args[@]+"${kit_args[@]}"} "$agent"
    else
        sbx create --name "$name" ${kit_args[@]+"${kit_args[@]}"} "$agent" "$workspace"
        primary=$workspace
    fi
    reset_sandbox_config_vars
    [[ -z ${model_override:-} ]] || sbx_cfg_model=$model_override
    if [[ -n ${instructions_path:-} ]]; then
        resolve_folder "$instructions_path"
        sbx_cfg_instructions=$resolved_folder
        sbx_cfg_instructions_mode=${instructions_mode:-file}
    fi
    save_sandbox_config "$name"
}
