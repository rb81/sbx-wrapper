# shellcheck shell=bash
gitea_kit=docker.io/sbx/gitea:latest

gitea_has_secret() {
    local secrets
    secrets=$(sbx secret ls --service gitea -q 2>/dev/null) || return 1
    [[ -n $secrets ]]
}

# Asks for GITEA_HOST when it is not set, then checks that a Gitea token is stored.
prepare_gitea() {
    local answer secrets
    if [[ -z ${GITEA_HOST:-} ]]; then
        [[ -t 0 && -t 2 ]] ||
            die "GITEA_HOST is not set. Set it in the environment or in $config_file, for example GITEA_HOST=git.example.com."
        while :; do
            printf 'Gitea host, without https:// (for example git.example.com): ' >&2
            IFS= read -r answer || die "Could not read the Gitea host."
            answer=${answer//[[:space:]]/}
            valid_gitea_host "$answer" && break
            printf 'Use a host name, optionally with a port, such as git.example.com:3000.\n' >&2
        done
        GITEA_HOST=$answer
        save_setting GITEA_HOST "$GITEA_HOST"
        printf 'Saved GITEA_HOST=%s to %s.\n' "$GITEA_HOST" "$config_file" >&2
    fi
    secrets=$(sbx secret ls --service gitea -q) || die "Could not list secrets."
    [[ -n $secrets ]] || die "No Gitea token is stored. Run: sbx secret set gitea"
}

# Prints on, off, or unknown: whether the sandbox was created with the Gitea kit.
gitea_kit_state() {
    local details
    details=$(sbx inspect "$1" --json 2>/dev/null) &&
        jq -e . <<<"$details" >/dev/null 2>&1 || { printf 'unknown'; return 0; }
    if jq -e 'tostring | contains("sbx/gitea")' <<<"$details" >/dev/null 2>&1; then
        printf 'on'
    else
        printf 'off'
    fi
}

# Guided Gitea setup for the TUI: sets GITEA_HOST and stores either the kit
# service secret (sbx secret set gitea) or a custom host secret
# (sbx secret set-custom). Returns 0 on completion, 1 on cancel.
gitea_setup_tui() {
    local answer host env_name header scope_name was_active=$tui_active mode
    tui_suspend
    printf '\n  %sGuided Gitea setup%s\n' "$style_bold" "$style_reset" >&2
    printf '  %sConfigures your Gitea host and stores your access token in sbx.%s\n' "$style_dim" "$style_reset" >&2
    printf '  %sToken scopes: write:repository (add write:issue for issues and PRs).%s\n\n' "$style_dim" "$style_reset" >&2

    while :; do
        if [[ -n ${GITEA_HOST:-} ]]; then
            printf '  Gitea host without https:// [%s]: ' "$GITEA_HOST" >&2
        else
            printf '  Gitea host without https:// (for example git.example.com): ' >&2
        fi
        IFS= read -r host || { [[ -z $was_active ]] || tui_resume; return 1; }
        host=${host//[[:space:]]/}
        [[ -n $host ]] || host=${GITEA_HOST:-}
        if valid_gitea_host "$host"; then
            GITEA_HOST=$host
            save_setting GITEA_HOST "$GITEA_HOST"
            printf '  %sSaved GITEA_HOST=%s%s\n\n' "$style_green" "$GITEA_HOST" "$style_reset" >&2
            break
        fi
        printf '  %sUse a host name, optionally with a port, such as git.example.com:3000.%s\n' "$style_yellow" "$style_reset" >&2
    done

    printf '  How should the Gitea token be stored?\n' >&2
    printf '    [1] Standard Gitea kit secret  (sbx secret set gitea) — recommended for --gitea\n' >&2
    printf '    [2] Custom host secret         (sbx secret set-custom --host %s)\n' "$GITEA_HOST" >&2
    printf '    [3] Skip token step            (keep host only)\n' >&2
    printf '  Choice [1]: ' >&2
    IFS= read -r mode || { [[ -z $was_active ]] || tui_resume; return 1; }
    mode=${mode:-1}
    case $mode in
        1)
            printf '\n  Running: sbx secret set gitea\n' >&2
            sbx secret set gitea || printf '  %ssbx secret set gitea failed.%s\n' "$style_red" "$style_reset" >&2
            tui_pause
            ;;
        2)
            printf '\n  Environment variable inside sandbox [GITEA_TOKEN]: ' >&2
            IFS= read -r env_name || { [[ -z $was_active ]] || tui_resume; return 1; }
            env_name=${env_name:-GITEA_TOKEN}
            printf '  HTTP header for proxy injection [Authorization]: ' >&2
            IFS= read -r header || { [[ -z $was_active ]] || tui_resume; return 1; }
            header=${header:-Authorization}
            printf '  Scope to one sandbox name (leave empty for global): ' >&2
            IFS= read -r scope_name || { [[ -z $was_active ]] || tui_resume; return 1; }
            local custom_args=(--host "$GITEA_HOST" --env "$env_name" --header "$header")
            [[ -z $scope_name ]] || custom_args+=(--sandbox "$scope_name")
            printf '\n  Running: sbx secret set-custom %s\n' "${custom_args[*]}" >&2
            printf '  %sEnter your Gitea token at the prompt below (minimum 8 characters).%s\n' "$style_dim" "$style_reset" >&2
            sbx secret set-custom "${custom_args[@]}" ||
                printf '  %ssbx secret set-custom failed.%s\n' "$style_red" "$style_reset" >&2
            tui_pause
            ;;
        3) ;;
        *)
            printf '  %sUnknown choice; skipped token step.%s\n' "$style_yellow" "$style_reset" >&2
            tui_pause
            ;;
    esac
    [[ -z $was_active ]] || tui_resume
    return 0
}
