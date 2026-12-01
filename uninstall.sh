#!/bin/bash
set -euo pipefail

if [[ $# -gt 1 || ( $# -eq 1 && -z $1 ) ]]; then
    printf 'Usage: bash uninstall.sh [INSTALL_DIRECTORY]\n' >&2
    exit 1
fi

destination=${1:-"$HOME/.local/bin"}
share_dir="$(dirname -- "$destination")/share/sbxw"
rm -f -- "$destination/sbxw" "$destination/sbx-opencode" "$destination/sbx-copilot"
rm -f -- "$share_dir"/*.sh "$share_dir"/harness/*.sh
rm -f -- "$share_dir/sbxw" "$share_dir"/lib/*.sh "$share_dir"/lib/harness/*.sh
rmdir -- "$share_dir/harness" "$share_dir/lib/harness" "$share_dir/lib" "$share_dir" 2>/dev/null || true
printf 'Removed sbxw from %s\n' "$destination"
