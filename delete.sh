#!/usr/bin/env bash
# delete.sh — Delete a downloaded model from this machine.
#
# Usage: ./delete.sh [qwen|inkling] [confirm]
# The first run says what would be deleted and how much; nothing is deleted
# until you run it again with confirm. The model running now can't be deleted.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

running() { have podman && podman ps --format '{{.Names}}' 2>/dev/null | grep -qx "$1"; }

TARGET="${1:-}"
CONFIRM="${2:-}"
case "$TARGET" in
    qwen|inkling) ;;
    *) echo "Usage: ./delete.sh [qwen|inkling] [confirm]" >&2; exit 1 ;;
esac

declare -n label="MODEL_LABEL_$TARGET"
declare -n container="MODEL_CONTAINER_$TARGET"
dir="$(model_dir "$TARGET")"

if [ ! -d "$dir" ]; then
    echo "$label is not installed ($dir)."
    exit 0
fi
if running "$container"; then
    echo "$label is running now. Stop it first: ./stop.sh"
    exit 1
fi

size=$(du -sh "$dir" 2>/dev/null | cut -f1)
if [ "$CONFIRM" != "confirm" ]; then
    echo "This deletes the $label model (~$size) from: $dir"
    echo "$label can't run until it is downloaded again."
    echo "To delete, run: ./delete.sh $TARGET confirm (or /halogen delete $TARGET confirm)"
    exit 0
fi
rm -rf -- "$dir"
echo "Deleted $label ($size) from $dir."
