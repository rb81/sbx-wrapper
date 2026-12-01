# shellcheck shell=bash
# The agent sees only a generated AGENTS.md in a cache folder, mounted read-only.
# The source folder is never mounted.
instructions_cache_root=${XDG_CACHE_HOME:-$HOME/.cache}/sbxw/instructions

hash_text() {
    if command -v shasum >/dev/null 2>&1; then
        shasum -a 256 | cut -c1-16
    else
        sha256sum | cut -c1-16
    fi
}

# Regenerates the AGENTS.md for folder $1 in mode $2 (file or tree). Sets
# instructions_dir to the folder that holds it and instructions_file to the
# file itself.
prepare_instructions() {
    local source_dir=$1 mode=$2 key dir tmp file rel
    case $mode in
        file|tree) ;;
        *) die "--instructions-mode must be file or tree." ;;
    esac
    resolve_folder "$source_dir"
    source_dir=$resolved_folder
    key=$(printf '%s\n%s' "$mode" "$source_dir" | hash_text)
    dir="$instructions_cache_root/$key"
    mkdir -p -- "$dir"
    tmp=$(mktemp "$dir/.AGENTS.XXXXXX")
    case $mode in
        file)
            [[ -f $source_dir/AGENTS.md ]] || { rm -f -- "$tmp"; die "No AGENTS.md in $source_dir."; }
            cat -- "$source_dir/AGENTS.md" > "$tmp"
            ;;
        tree)
            while IFS= read -r file; do
                rel=${file#"$source_dir"/}
                {
                    printf '<!-- %s -->\n' "$rel"
                    cat -- "$file"
                    printf '\n'
                } >> "$tmp"
            done < <(find "$source_dir" -name AGENTS.md -type f | LC_ALL=C sort)
            [[ -s $tmp ]] || { rm -f -- "$tmp"; die "No AGENTS.md below $source_dir."; }
            ;;
    esac
    chmod -- 644 "$tmp"
    mv -f -- "$tmp" "$dir/AGENTS.md"
    instructions_dir=$dir
    instructions_file=$dir/AGENTS.md
}
