#!/usr/bin/env bash
# installed.sh — Show which Halogen Flash models are on this machine.
#
# Labels, folders, and container names come from the model registry in
# lib/common.sh, which reads them from run.sh and config.env. A drift the
# registry can see is reported under the model's line.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

running() { have podman && podman ps --format '{{.Names}}' 2>/dev/null | grep -qx "$1"; }

echo "Installed models:"
for key in "${MODEL_KEYS[@]}"; do
    declare -n label="MODEL_LABEL_$key"
    declare -n container="MODEL_CONTAINER_$key"
    dir="$(model_dir "$key")"
    live=""
    if running "$container"; then live=" — running now"; fi
    if [ -d "$dir" ]; then
        echo "$label: installed in $dir ($(du -sh "$dir" 2>/dev/null | cut -f1))$live"
    else
        echo "$label: not installed ($dir)"
    fi
    drift="$(model_dir_check "$key" || true)"
    [ -n "$drift" ] && echo "  Warning: $drift"
    unset -n label container
done
