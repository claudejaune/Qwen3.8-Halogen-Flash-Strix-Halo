#!/usr/bin/env bash
# swap.sh — Switch the running model in the background and wait until it answers.
#
# Usage: ./swap.sh [qwen|inkling]
#   no argument  show which model is running now, without switching
# Unlike ./switch.sh, this starts the model detached: no terminal stays open,
# and the script exits once the model answers. Use stop.sh to stop it.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GRACE=60
READY_TIMEOUT=600

have() { command -v "$1" &>/dev/null; }

if ! have podman || ! have curl; then
    echo "Error: podman and curl are needed." >&2
    exit 1
fi

running() { podman ps --format '{{.Names}}' 2>/dev/null | grep -qx "$1"; }

stop_one() {
    if running "$1"; then
        echo "Stopping $2..."
        podman stop -t "$GRACE" "$1"
    fi
}

API_KEY=""
PORT=8731
if [ -f "$SCRIPT_DIR/config.env" ]; then
    API_KEY=$(grep -m1 '^HALOGEN_API_KEY=' "$SCRIPT_DIR/config.env" | cut -d= -f2-)
    PORT=$(grep -m1 '^PORT=' "$SCRIPT_DIR/config.env" | cut -d= -f2-)
    PORT="${PORT:-8731}"
fi

TARGET="${1:-}"
case "$TARGET" in
    qwen|inkling) ;;
    "")
        if running halogen-inkling; then
            name=halogen-inkling; label=Inkling
        elif running halogen-flash; then
            name=halogen-flash; label=Qwen3.8-Flash-Next
        else
            echo "Halogen Flash: not running."
            echo "Start it: ./swap.sh qwen (or ./run.sh), or ./swap.sh inkling"
            exit 0
        fi
        status=$(podman ps --format '{{.Status}}' --filter "name=^${name}$")
        version=$(podman inspect "$name" --format '{{range .Config.Env}}{{println .}}{{end}}' 2>/dev/null | sed -n 's/^HALOGEN_IMAGE_VERSION=//p')
        echo "Halogen Flash: running — $label"
        echo "Server: $status, port $PORT${version:+, version $version}"
        curl -s -m 5 -H "Authorization: Bearer ${API_KEY:-none}" "http://127.0.0.1:${PORT}/v1/models" \
            | python3 -c 'import json,sys; d=json.load(sys.stdin)["data"][0]; print("Model:", d["id"], "| context:", d.get("max_model_len", d.get("context_length", "?")), "tokens")' 2>/dev/null || true
        exit 0
        ;;
    *)
        echo "Error: unknown model: $TARGET (usage: ./swap.sh [qwen|inkling])" >&2
        exit 1
        ;;
esac

stop_one halogen-flash "Qwen3.8-Flash-Next"
stop_one halogen-inkling "Inkling"

if [ "$TARGET" = inkling ]; then
    setsid nohup "$SCRIPT_DIR/run.sh" inkling >/dev/null 2>&1 &
else
    setsid nohup "$SCRIPT_DIR/run.sh" >/dev/null 2>&1 &
fi

echo "Starting ${TARGET}... waiting for it to answer (a cold start reads the model first, a few minutes)."
deadline=$(( $(date +%s) + READY_TIMEOUT ))
while ! curl -sf -m 3 -H "Authorization: Bearer ${API_KEY:-none}" "http://127.0.0.1:${PORT}/v1/models" >/dev/null 2>&1; do
    if [ "$(date +%s)" -ge "$deadline" ]; then
        echo "Error: ${TARGET} did not answer within $(( READY_TIMEOUT / 60 )) minutes. Check: podman logs ${TARGET}" >&2
        exit 1
    fi
    sleep 5
done

if [ "$TARGET" = inkling ]; then
    echo "Live: Inkling"
else
    echo "Live: Qwen3.8-Flash-Next"
fi
