#!/bin/bash
set -euo pipefail

source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
destination=${1:-"$HOME/.local/bin"}
mkdir -p "$destination"
destination=$(cd -- "$destination" && pwd -P)
share_dir="$(dirname -- "$destination")/share/sbxw"

# Clean up any leftover files from older installs.
rm -f -- "$share_dir"/*.sh "$share_dir"/harness/*.sh
rm -f -- "$share_dir/sbxw" "$share_dir"/lib/*.sh "$share_dir"/lib/harness/*.sh
rmdir -- "$share_dir/lib/harness" "$share_dir/lib" 2>/dev/null || true

mkdir -p "$share_dir/harness"
rm -f -- "$destination/sbxw"
install -m 755 "$source_dir/sbxw" "$destination/sbxw"
install -m 644 "$source_dir"/lib/*.sh "$share_dir/"
install -m 644 "$source_dir"/lib/harness/*.sh "$share_dir/harness/"
rm -f -- "$destination/sbx-opencode" "$destination/sbx-copilot"
printf 'Installed sbxw in %s (modules in %s)\n' "$destination" "$share_dir"
printf 'Removed the old sbx-opencode and sbx-copilot commands from %s\n' "$destination"
printf 'Ensure that directory is on your PATH.\n'
