# shellcheck shell=bash
opencode_provider_config() {
    local providers_json
    providers_json=$(printf '%s\n' "${opencode_providers[@]}" | jq -R . | jq -sc .)
    jq -nc --arg model "$SBXW_OPENCODE_MODEL" --argjson providers "$providers_json" \
        --arg default_agent "${SBXW_OPENCODE_DEFAULT_AGENT:-}" \
        --arg instructions "${instructions_file:-}" \
        --arg sandbox_instructions "${sandbox_instructions_file:-}" '
        {
            model: $model,
            policies: ([{action: "provider.use", resource: "*", effect: "deny"}] +
                ($providers | map({action: "provider.use", resource: ., effect: "allow"})))
        }
        | if $default_agent == "" then . else . + {default_agent: $default_agent} end
        | ([$instructions, $sandbox_instructions] | map(select(length > 0))) as $instruction_files
        | if ($instruction_files | length) == 0 then . else . + {instructions: $instruction_files} end'
}

opencode_cli_config() {
    local theme=${SBXW_OPENCODE_THEME:-} mode=${SBXW_OPENCODE_THEME_MODE:-}
    [[ -n $theme || -n $mode ]] || return 0
    jq -nc --arg name "$theme" --arg mode "$mode" '
        {theme: (
            (if $name == "" then {} else {name: $name} end) +
            (if $mode == "" then {} else {mode: $mode} end)
        )}'
}

# Updates OpenCode in the sandbox and migrates it to V2.
opencode_prepare() {
    local name=$1
    printf 'Updating OpenCode in %s...\n' "$name" >&2
    sbx exec "$name" bash -c '
        set -euo pipefail
        major_version() {
            local version
            version=$(opencode --version)
            if [[ $version =~ (^|[[:space:]])v?([0-9]+)\. ]]; then
                printf "%s\n" "${BASH_REMATCH[2]}"
            else
                printf "Cannot parse OpenCode version: %s\n" "$version" >&2
                return 1
            fi
        }
        update_ok=1
        opencode upgrade || update_ok=0
        hash -r
        major=$(major_version)
        if [[ $major == 1 ]]; then
            opencode upgrade --major || update_ok=0
            hash -r
        fi
        major=$(major_version)
        if [[ $major -lt 2 ]]; then
            printf "OpenCode migration did not install V2; launch aborted.\n" >&2
            exit 1
        fi
        if [[ $update_ok == 0 ]]; then
            printf "OpenCode update failed; continuing with V%s.\n" "$major" >&2
        fi
        opencode --version
    '
}

# Starts OpenCode. Sets agent_status to its exit status.
opencode_run() {
    local name=$1 provider_config cli_config cli_env=()
    shift
    provider_config=$(opencode_provider_config)
    cli_config=$(opencode_cli_config)
    [[ -z $cli_config ]] || cli_env=(-e "OPENCODE_CLI_CONFIG_CONTENT=$cli_config")
    agent_status=0
    harness_sbx opencode run --name "$name" \
        -e OPENCODE_DISABLE_FREE_MODELS=1 \
        -e "OPENCODE_CONFIG_CONTENT=$provider_config" \
        ${cli_env[@]+"${cli_env[@]}"} -- "$@" || agent_status=$?
}
