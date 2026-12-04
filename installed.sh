#!/usr/bin/env bash
# installed.sh — Show which Halogen Flash models are on this machine.
#
# Labels, folders, and container names come from the model registry in
# lib/common.sh, which reads them from run.sh and config.env. A drift the
# registry can see is reported under the model's line. The layout matches
# status.sh: a label column and one readable line per model.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

hfs_init_colors

echo "${C_BOLD}Halogen Flash${C_OFF} — models on this machine:"
for key in "${MODEL_KEYS[@]}"; do
    declare -n label="MODEL_LABEL_$key"
    declare -n container="MODEL_CONTAINER_$key"
    dir="$(model_dir "$key")"
    shown="${dir/#$HOME/~}"
    if [ -d "$dir" ]; then
        state="${C_GREEN}installed${C_OFF} · $(du -sh "$dir" 2>/dev/null | cut -f1)"
        newest="$(find "$dir" -name '*.hgn' -printf '%TY-%Tm-%Td\n' 2>/dev/null | sort -r | head -1)"
        [ -n "$newest" ] && state="$state · since $newest"
        podman_container_running "$container" && state="$state · ${C_BOLD}running now${C_OFF}"
    else
        state="${C_YELLOW}not installed${C_OFF} · $shown"
    fi
    printf '  %-20s%s\n' "$label" "$state"
    drift="$(model_dir_check "$key" || true)"
    [ -n "$drift" ] && echo "    Warning: $drift"
    unset -n label container
done
