# shellcheck shell=bash
# Every agent that sbxw can launch. To add one, write lib/harness/NAME.sh with
# NAME_prepare and NAME_run, then add NAME here and a line to harness_features.
harness_names="opencode copilot"

harness_dir=${BASH_SOURCE[0]%/*}
for harness in $harness_names; do
    # shellcheck source=/dev/null
    source "$harness_dir/$harness.sh"
done

harness_known() {
    case " $harness_names " in
        *" $1 "*) return 0 ;;
    esac
    return 1
}

# Prints the features a harness supports: gitea, instructions.
harness_features() {
    case $1 in
        opencode) printf 'gitea instructions' ;;
        copilot) printf 'gitea instructions' ;;
    esac
}

harness_supports() {
    [[ " $(harness_features "$1") " == *" $2 "* ]]
}

# Runs sbx for the agent $1 with the remaining arguments. Inside herdr
# (HERDR_ENV=1) the agent name goes in HERDR_AGENT, for that command only.
harness_sbx() {
    local agent=$1
    shift
    if [[ ${HERDR_ENV:-} == 1 ]]; then
        env HERDR_AGENT="$agent" sbx "$@"
    else
        sbx "$@"
    fi
}
