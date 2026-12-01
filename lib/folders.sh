# shellcheck shell=bash
# Sets resolved_folder to the absolute path of an existing folder.
resolve_folder() {
    local path=$1
    [[ -n $path ]] || die "Folder path cannot be empty."
    [[ $path != *:* ]] || die "Folder paths cannot contain ':': $path"
    [[ -d $path ]] || die "Not a folder: $path"
    resolved_folder=$(cd -- "$path" && pwd -P) || die "Cannot read folder: $path"
}

# Like resolve_folder, but also accepts an absolute path to a folder that was
# deleted, so that it can still be detached.
resolve_detach_folder() {
    local path=$1
    if [[ -d $path ]]; then
        resolve_folder "$path"
    elif [[ $path == /* && $path != *:* ]]; then
        resolved_folder=$path
    else
        die "Not a folder: $path (use an absolute path for a folder that no longer exists)"
    fi
}

empty_record='{"version":1,"attachments":[]}'

# Reads the folder record from the sandbox into record. Starts the sandbox.
read_record() {
    local name=$1 json
    json=$(sbx exec "$name" sh -c 'cat /etc/sbxw/attachments.json 2>/dev/null || printf "%s\n" "$1"' sh "$empty_record") ||
        die "Could not read the folder record in $name."
    jq -e '.version == 1 and (.attachments | type == "array")' <<<"$json" >/dev/null 2>&1 ||
        die "The folder record in $name is not valid. Remove /etc/sbxw/attachments.json in the sandbox to reset it."
    record=$json
}

# Writes the folder record as root. Returns non-zero on failure.
write_record() {
    local name=$1 json=$2
    sbx exec -u root "$name" sh -c \
        'mkdir -p /etc/sbxw && printf "%s\n" "$1" > /etc/sbxw/attachments.json.tmp && mv /etc/sbxw/attachments.json.tmp /etc/sbxw/attachments.json' \
        sh "$json" || return 1
    record=$json
}

mount_spec() {
    if [[ $2 == ro ]]; then
        printf '%s:%s:ro' "$1" "$1"
    else
        printf '%s' "$1"
    fi
}

# attach_folder NAME HOST_PATH MODE LIFETIME
attach_folder() {
    local name=$1 host=$2 mode=$3 lifetime=$4 current updated
    if [[ $host == "$primary" ]]; then
        printf '%s is the primary folder of %s. Nothing to attach.\n' "$host" "$name" >&2
        return 0
    fi
    current=$(jq -r --arg p "$host" \
        'first(.attachments[] | select(.path == $p) | "\(.mode) \(.lifetime)") // empty' <<<"$record")
    if [[ -n $current ]]; then
        printf '%s is already attached to %s (%s). Detach it first to change it.\n' \
            "$host" "$name" "$current" >&2
        return 0
    fi
    sbx mount "$name" "$(mount_spec "$host" "$mode")" >/dev/null ||
        die "Could not attach $host to $name."
    updated=$(jq -c --arg p "$host" --arg m "$mode" --arg l "$lifetime" \
        '.attachments += [{path: $p, mode: $m, lifetime: $l}]' <<<"$record")
    if ! write_record "$name" "$updated"; then
        sbx umount "$name" "$host" >/dev/null 2>&1 || true
        die "Could not record $host in $name, so it was detached again."
    fi
    if [[ $lifetime == once ]]; then
        session_once+=("$host")
    fi
    printf 'Attached %s to %s (%s, %s).\n' "$host" "$name" "$mode" "$lifetime" >&2
}

# detach_folder NAME HOST_PATH
detach_folder() {
    local name=$1 host=$2 lifetime updated
    if [[ $host == "$primary" ]]; then
        die "$host is the primary folder of $name and cannot be detached."
    fi
    lifetime=$(jq -r --arg p "$host" \
        'first(.attachments[] | select(.path == $p) | .lifetime) // empty' <<<"$record")
    [[ -n $lifetime ]] || die "$host is not attached to $name."
    sbx umount "$name" "$host" >/dev/null ||
        die "Could not detach $host from $name."
    updated=$(jq -c --arg p "$host" '.attachments |= map(select(.path != $p))' <<<"$record")
    write_record "$name" "$updated" ||
        die "Detached $host, but could not update the folder record in $name. Run: sbxw folders $name"
    printf 'Detached %s from %s.\n' "$host" "$name" >&2
}

# Runs before the agent starts: removes leftovers from earlier sessions,
# attaches the --attach folders, and offers the current folder if it is new.
prepare_attachments() {
    local name=$1 host stale updated answer
    stale=$(jq -r '.attachments[] | select(.lifetime == "once") | .path' <<<"$record")
    while IFS= read -r host; do
        [[ -n $host ]] || continue
        printf 'Detaching %s, left attached by an earlier session.\n' "$host" >&2
        sbx umount "$name" "$host" >/dev/null ||
            die "Could not detach $host from $name. Run: sbxw detach $name $host"
    done <<<"$stale"
    if [[ -n $stale ]]; then
        updated=$(jq -c '.attachments |= map(select(.lifetime != "once"))' <<<"$record")
        write_record "$name" "$updated" ||
            die "Could not update the folder record in $name."
    fi
    for host in ${attach_paths[@]+"${attach_paths[@]}"}; do
        attach_folder "$name" "$host" "$attach_mode" "$attach_lifetime"
    done
    if [[ -n $offer_folder && ${#attach_paths[@]} -eq 0 && $workspace != "$primary" ]] &&
        ! jq -e --arg p "$workspace" 'any(.attachments[]; .path == $p)' <<<"$record" >/dev/null; then
        printf 'Attach %s to %s? [n]o / [o]nce / [a]lways: ' "$workspace" "$name" >&2
        IFS= read -r answer || answer=
        case $answer in
            o|once) attach_folder "$name" "$workspace" rw once ;;
            a|always) attach_folder "$name" "$workspace" rw always ;;
        esac
    fi
}

# Detaches the --once folders attached by this session and removes them from
# the record. Runs on exit.
release_once_folders() {
    local host paths_json updated
    ((${#session_once[@]})) || return 0
    for host in "${session_once[@]}"; do
        sbx umount "$launch_name" "$host" >/dev/null 2>&1 ||
            printf 'sbxw: could not detach %s. Run: sbxw detach %s %s\n' \
                "$host" "$launch_name" "$host" >&2
    done
    paths_json=$(jq -cn '$ARGS.positional' --args "${session_once[@]}")
    read_record "$launch_name"
    updated=$(jq -c --argjson ps "$paths_json" \
        '.attachments |= map(select(.path as $p | ($ps | any(. == $p)) | not))' <<<"$record")
    write_record "$launch_name" "$updated" ||
        printf 'sbxw: could not update the folder record in %s.\n' "$launch_name" >&2
    session_once=()
}

show_folders() {
    local path mode lifetime
    printf '%-64s %-5s %s\n' FOLDER MODE LIFETIME
    if [[ -n $primary ]]; then
        printf '%-64s %-5s %s\n' "$primary" rw primary
    else
        printf '%-64s %-5s %s\n' "(no folder)" - primary
    fi
    while IFS=$'\t' read -r path mode lifetime; do
        printf '%-64s %-5s %s\n' "$path" "$mode" "$lifetime"
    done < <(jq -r '.attachments[] | [.path, .mode, .lifetime] | @tsv' <<<"$record")
}
