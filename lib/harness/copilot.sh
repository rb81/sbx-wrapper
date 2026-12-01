# shellcheck shell=bash
# Updates Copilot in the sandbox, checks the flags sbxw needs, and writes the
# default model and tier into its settings file.
copilot_prepare() {
    local name=$1
    printf 'Updating Copilot in %s...\n' "$name" >&2
    sbx exec "$name" sh -c '
        copilot update || printf "Copilot update failed; checking the installed version.\n" >&2
        if ! copilot --help | grep -q -- --sync-session; then
            printf "%s has no --sync-session option; launch aborted.\n" "$(copilot --version | head -n 1)" >&2
            exit 1
        fi
    '
    sbx exec "$name" sh -c '
        set -eu
        home=${COPILOT_HOME:-$HOME/.copilot}
        file=$home/settings.json
        mkdir -p "$home"
        [ -f "$file" ] || printf "{}\n" > "$file"
        jq --arg model "$1" --arg tier "$2" ".model = \$model | .autoTier = \$tier" "$file" > "$file.tmp"
        mv "$file.tmp" "$file"
    ' sbxw "$SBXW_COPILOT_MODEL" "$SBXW_COPILOT_TIER"
}

# Starts Copilot in the primary folder, if there is one. Sets agent_status to
# its exit status.
copilot_run() {
    local name=$1 workdir_args=() env_args=()
    shift
    [[ -z $primary ]] || workdir_args=(-w "$primary")
    [[ -z $instructions_dir ]] || env_args=(-e "COPILOT_CUSTOM_INSTRUCTIONS_DIRS=$instructions_dir")
    agent_status=0
    harness_sbx copilot exec -it ${env_args[@]+"${env_args[@]}"} \
        ${workdir_args[@]+"${workdir_args[@]}"} "$name" \
        copilot --yolo --sync-session=off "$@" || agent_status=$?
}
