#!/usr/bin/env bash
# use.sh — Make one installed model the one that runs, and wait until it answers.
#
# Usage: ./use.sh <model> [--force]
#   no argument  show which model is running now, without switching
#   --force      restart the model even when it already runs
# The model starts detached: no terminal stays open, and the script exits
# once the model answers. Use stop.sh to stop it. Switching to the model
# that already runs changes nothing unless --force is given.
# Model names, labels, and containers come from the registry in lib/common.sh.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"
READY_TIMEOUT="${READY_TIMEOUT:-600}"

if ! have podman || ! have curl; then
    echo "Error: podman and curl are needed." >&2
    exit 1
fi

TARGET=""
FORCE=0
for arg in "$@"; do
    case "$arg" in
        --force) FORCE=1 ;;
        *)
            if [ -n "$TARGET" ]; then
                echo "Usage: ./use.sh <model> [--force]" >&2
                exit 1
            fi
            TARGET="$arg"
            ;;
    esac
done

if [ -z "$TARGET" ]; then
    if [ "$FORCE" -eq 1 ]; then
        echo "Usage: ./use.sh <model> [--force] — --force needs a model to restart" >&2
        exit 1
    fi
    exec "$SCRIPT_DIR/status.sh"
fi
case " ${MODEL_KEYS[*]} " in
    *" $TARGET "*) ;;
    *)
        list=""
        for key in "${MODEL_KEYS[@]}"; do
            [ -d "$(model_dir "$key")" ] && list="${list:+$list, }$key"
        done
        echo "Unknown model: ${TARGET}. Installed: ${list:-none}. Run ./installed.sh for details." >&2
        exit 1
        ;;
esac

declare -n label="MODEL_LABEL_$TARGET"
declare -n container="MODEL_CONTAINER_$TARGET"
dir="$(model_dir "$TARGET")"
if [ ! -d "$dir" ]; then
    echo "$label is not installed ($dir). Run ./setup.sh to download it." >&2
    exit 1
fi

if [ "$FORCE" -eq 0 ] && podman_container_running "$container"; then
    echo "$label is already running. Nothing changed; add --force to restart it."
    exit 0
fi

# The search service borrows the model's network: it must be gone before a
# model stops. The hook after the start below rebuilds it.
search_down

for key in "${MODEL_KEYS[@]}"; do
    declare -n other="MODEL_CONTAINER_$key"
    declare -n other_label="MODEL_LABEL_$key"
    if podman_container_running "$other"; then
        echo "Stopping $other_label..."
        podman stop -t "$HFS_GRACE" "$other"
    elif podman_container_exists "$other"; then
        echo "Removing stopped $other_label..."
        podman rm "$other"
    fi
    unset -n other other_label
done

# run.sh starts the first registry model by default; the others name
# themselves as its argument.
if [ "$TARGET" = "${MODEL_KEYS[0]}" ]; then
    setsid nohup "$SCRIPT_DIR/run.sh" </dev/null >/dev/null 2>&1 &
else
    setsid nohup "$SCRIPT_DIR/run.sh" "$TARGET" </dev/null >/dev/null 2>&1 &
fi

# The search service must answer before the server finishes starting: the
# server checks the search address once at startup and remembers the answer.
# The service borrows the model's network, so it can start the moment the
# model's container is up — while the model is still loading.
if search_configured; then
    for _ in $(seq 30); do
        podman_container_running "$container" && break
        sleep 1
    done
    "$SCRIPT_DIR/search.sh" start || true
fi

echo "Starting ${TARGET}... waiting for it to answer (a cold start reads the model first, a few minutes)."
API_KEY="$(server_setting HALOGEN_API_KEY)"
PORT="$(server_setting PORT)"
deadline=$(( $(date +%s) + READY_TIMEOUT ))
while ! curl -sf -m 3 -H "Authorization: Bearer ${API_KEY:-none}" "http://127.0.0.1:${PORT}/v1/models" >/dev/null 2>&1; do
    if [ "$(date +%s)" -ge "$deadline" ]; then
        echo "Error: ${TARGET} did not answer within $(( READY_TIMEOUT / 60 )) minutes. Check: podman logs ${container}" >&2
        exit 1
    fi
    sleep 5
done

echo "Live: $label"
