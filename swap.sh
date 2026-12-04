#!/usr/bin/env bash
# swap.sh — Switch the running model in the background and wait until it answers.
#
# Usage: ./swap.sh [qwen|inkling]
#   no argument  show which model is running now, without switching
# Unlike ./switch.sh, this starts the model detached: no terminal stays open,
# and the script exits once the model answers. Use stop.sh to stop it.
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

stop_one() {
    if podman_container_running "$1"; then
        echo "Stopping $2..."
        podman stop -t "$HFS_GRACE" "$1"
    fi
}

TARGET="${1:-}"
if [ -z "$TARGET" ]; then
    exec "$SCRIPT_DIR/status.sh"
fi
case " ${MODEL_KEYS[*]} " in
    *" $TARGET "*) ;;
    *)
        echo "Error: unknown model: $TARGET (usage: ./swap.sh [$(
            IFS='|'; printf '%s' "${MODEL_KEYS[*]}")])" >&2
        exit 1
        ;;
esac

# The search service borrows the model's network: it must be gone before a
# model stops. The hook after the start below rebuilds it.
search_down

for key in "${MODEL_KEYS[@]}"; do
    declare -n container="MODEL_CONTAINER_$key"
    declare -n label="MODEL_LABEL_$key"
    stop_one "$container" "$label"
    unset -n container label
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
    declare -n target_container="MODEL_CONTAINER_$TARGET"
    for _ in $(seq 30); do
        podman_container_running "$target_container" && break
        sleep 1
    done
    unset -n target_container
    "$SCRIPT_DIR/search.sh" start || true
fi

echo "Starting ${TARGET}... waiting for it to answer (a cold start reads the model first, a few minutes)."
API_KEY="$(server_setting HALOGEN_API_KEY)"
PORT="$(server_setting PORT)"
deadline=$(( $(date +%s) + READY_TIMEOUT ))
while ! curl -sf -m 3 -H "Authorization: Bearer ${API_KEY:-none}" "http://127.0.0.1:${PORT}/v1/models" >/dev/null 2>&1; do
    if [ "$(date +%s)" -ge "$deadline" ]; then
        echo "Error: ${TARGET} did not answer within $(( READY_TIMEOUT / 60 )) minutes. Check: podman logs ${TARGET}" >&2
        exit 1
    fi
    sleep 5
done

declare -n label="MODEL_LABEL_$TARGET"
echo "Live: $label"
