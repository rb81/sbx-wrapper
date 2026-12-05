# shellcheck shell=bash
# Copies optional instructions and SBXW context into the read-only cache.
instructions_cache_root=${XDG_CACHE_HOME:-$HOME/.cache}/sbxw/instructions

hash_text() {
    if command -v shasum >/dev/null 2>&1; then
        shasum -a 256 | cut -c1-16
    else
        sha256sum | cut -c1-16
    fi
}

# Sets resolved_instructions to an absolute, readable .md or .txt file path.
resolve_instructions() {
    local path=$1 parent
    [[ $path != *:* && $path != *$'\n'* && $path != *$'\r'* ]] ||
        die "Instructions paths cannot contain ':', carriage returns, or newlines."
    case $path in
        *.[mM][dD]|*.[tT][xX][tT]) ;;
        *) die "Instructions must be a .md or .txt file, not a folder: $path" ;;
    esac
    [[ -f $path && -r $path ]] || die "Not a readable instructions file: $path"
    parent=$(cd -- "$(dirname -- "$path")" && pwd -P) ||
        die "Cannot read instructions path: $path"
    resolved_instructions="$parent/$(basename -- "$path")"
}

# Migrate saved single-folder settings, but never silently flatten a tree.
stored_instructions_path() {
    local path=$1 mode=${2:-} file=$3
    if [[ $mode == tree ]]; then
        printf 'sbxw: folder-tree instructions are no longer supported in %s. Select one .md or .txt file in Edit settings or update this file.\n' "$file" >&2
    elif [[ -d $path ]]; then
        printf 'sbxw: using %s/AGENTS.md from legacy instructions in %s; save a file path instead.\n' "$path" "$file" >&2
        path=$path/AGENTS.md
    fi
    stored_instructions=$path
}

# Regenerates the native instructions copy and SBXW sandbox context.
prepare_instructions() {
    local source_file= key dir tmp context_tmp
    if [[ -n ${1:-} ]]; then
        resolve_instructions "$1"
        source_file=$resolved_instructions
        key=$(printf 'file:%s' "$source_file" | hash_text)
    else
        key=$(printf '%s' 'sbxw-sandbox-context-v1' | hash_text)
    fi
    dir="$instructions_cache_root/$key"
    mkdir -p -- "$dir"
    context_tmp=$(mktemp "$dir/.sandbox-context.XXXXXX")
    cat > "$context_tmp" <<'EOF'
# SBXW sandbox environment

This agent is running inside a Docker Sandbox managed by SBXW. Shell commands
you run are executed in that sandbox, not directly on the host. The project
workspace may be mounted into the sandbox.

You may install project dependencies and run relevant project checks and tests
inside this sandbox. Do not refuse solely because you believe the environment
is not isolated or that these actions would affect the host. If a command
fails, report its actual error or sandbox-policy limitation. Do not claim access
to host paths or services unless verified, and do not bypass sandbox policies.
EOF
    chmod -- 644 "$context_tmp"
    mv -f -- "$context_tmp" "$dir/sbxw-sandbox.instructions.md"
    if [[ -n $source_file ]]; then
        tmp=$(mktemp "$dir/.AGENTS.XXXXXX")
        cat -- "$source_file" > "$tmp" ||
            { rm -f -- "$tmp"; die "Cannot copy instructions: $source_file"; }
        chmod -- 644 "$tmp"
        mv -f -- "$tmp" "$dir/AGENTS.md"
    fi
    instructions_dir=$dir
    instructions_file=
    [[ -z $source_file ]] || instructions_file=$dir/AGENTS.md
    sandbox_instructions_file=$dir/sbxw-sandbox.instructions.md
}
