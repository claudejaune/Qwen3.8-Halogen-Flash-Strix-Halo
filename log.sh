#!/usr/bin/env bash
# log.sh — Show what the running model prints, live. Ctrl+C stops watching;
# the model keeps running.
#
# Usage: ./log.sh [--all]
#   --all  start from the first line of the current run
# Without --all the last 50 lines come first, so a long start does not
# scroll past the moment the model answered. The stream is the container's
# own output — the same lines run.sh prints, wherever it was started from.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

TAIL_ARGS=(--tail 50)
for arg in "$@"; do
    case "$arg" in
        --all) TAIL_ARGS=() ;;
        *)
            echo "Error: unknown argument: $arg (usage: ./log.sh [--all])" >&2
            exit 1
            ;;
    esac
done

if ! have podman; then
    echo "Error: podman is needed." >&2
    exit 1
fi

if ! key="$(running_model_key)"; then
    echo "No model is running, so there is nothing to watch. Start one with ./run.sh or ./use.sh <model>." >&2
    exit 1
fi

declare -n label="MODEL_LABEL_$key"
declare -n container="MODEL_CONTAINER_$key"
hfs_init_colors
echo "${C_DIM}Following ${label}. Ctrl+C stops watching; the model keeps running.${C_OFF}" >&2
exec podman logs --follow "${TAIL_ARGS[@]}" "$container"
