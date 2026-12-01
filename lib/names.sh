# shellcheck shell=bash
normalize_name() {
    LC_ALL=C printf '%s' "$1" |
        LC_ALL=C tr '[:upper:]' '[:lower:]' |
        LC_ALL=C sed -E 's/[^a-z0-9.-]+/-/g; s/^[.-]+//; s/-+$//'
}

valid_name() {
    [[ $1 =~ ^[a-z0-9][a-z0-9.-]+$ && $1 != default ]]
}

is_taken() {
    jq -e --arg name "$1" 'any(.[]; (.name | ascii_downcase) == $name)' \
        <<<"$inventory" >/dev/null
}

# Prints BASE when it is free, otherwise the first of BASE-2, BASE-3, ... that is free.
free_name() {
    local base=$1 n=2
    if ! is_taken "$base"; then
        printf '%s' "$base"
        return 0
    fi
    while is_taken "$base-$n"; do
        n=$((n + 1))
    done
    printf '%s-%s' "$base" "$n"
}

find_sandbox() {
    local normalized
    found=$(jq -r --arg name "$1" \
        'first(.[] | select(.name == $name) | .name) // empty' <<<"$inventory")
    if [[ -z $found ]]; then
        normalized=$(normalize_name "$1")
        found=$(jq -r --arg name "$normalized" \
            'first(.[] | select((.name | ascii_downcase) == $name) | .name) // empty' \
            <<<"$inventory")
    fi
}

# Sets found to the most recently used sandbox of agent $1 whose primary folder
# is $2, or leaves it empty when there is none.
find_folder_sandbox() {
    found=$(jq -r --arg agent "$1" --arg folder "$2" '
        [.[] | select(.agent == $agent and (((.workspaces // [])[0]) // "") == $folder)]
        | sort_by(.last_used_at // "") | reverse | first | .name // empty' <<<"$inventory")
}

primary_folder() {
    jq -r --arg n "$1" \
        'first(.[] | select(.name == $n) | ((.workspaces // [])[0] // empty)) // empty' \
        <<<"$inventory"
}

# Sets default_name to the name suggested for a new sandbox: the current folder's
# name, or with --new, the first free name built from it.
suggest_name() {
    default_name=
    if [[ -z $no_folder ]]; then
        default_name=$(normalize_name "$(basename -- "$workspace")")
        valid_name "$default_name" || default_name=
    fi
    if [[ -n $new_sandbox && -n $default_name ]]; then
        default_name=$(free_name "$default_name")
    fi
}

prompt_for_name() {
    local label
    while :; do
        if [[ -n $default_name ]]; then
            printf 'Sandbox name [%s]: ' "$default_name" >&2
        else
            printf 'Sandbox name: ' >&2
        fi
        IFS= read -r label || die "Could not read a sandbox name."
        [[ -n $label ]] || label=$default_name
        name=$(normalize_name "$label")
        if ! valid_name "$name"; then
            printf 'Use at least two letters or numbers; "default" is reserved.\n' >&2
        elif is_taken "$name"; then
            printf "Name '%s' is already taken. Choose another name.\n" "$name" >&2
        else
            return 0
        fi
    done
}
