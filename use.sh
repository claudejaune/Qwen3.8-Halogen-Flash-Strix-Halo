#!/usr/bin/env bash
# use.sh — Switch the running model to an installed one.
#
# Usage: ./use.sh [qwen|inkling]
# Only models already installed can be used; ./installed.sh lists them.
# The switch waits until the new model answers before the script ends.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

TARGET="${1:-}"
case " ${MODEL_KEYS[*]} " in
    *" $TARGET "*) ;;
    *)
        list=""
        for key in "${MODEL_KEYS[@]}"; do
            [ -d "$(model_dir "$key")" ] && list="${list:+$list, }$key"
        done
        echo "Unknown model: ${TARGET:-<none>}. Installed: ${list:-none}. Run ./installed.sh for details."
        exit 1
        ;;
esac

declare -n label="MODEL_LABEL_$TARGET"
dir="$(model_dir "$TARGET")"
if [ ! -d "$dir" ]; then
    echo "$label is not installed ($dir). Run ./setup.sh to download it."
    exit 1
fi

exec "$SCRIPT_DIR/swap.sh" "$TARGET"
