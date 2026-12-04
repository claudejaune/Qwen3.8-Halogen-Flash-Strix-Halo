#!/usr/bin/env bash
# switch.sh — Stop the running model and start the other one.
#
# Usage: ./switch.sh [qwen|inkling]
#   no argument  start the model that is not running now
# Runs in the foreground, like ./run.sh. Use stop.sh from another terminal to stop.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GRACE=60

have() { command -v "$1" &>/dev/null; }

if ! have podman; then
    echo "Error: podman not found." >&2
    exit 1
fi

running() { podman ps --format '{{.Names}}' 2>/dev/null | grep -qx "$1"; }

stop_one() {
    if running "$1"; then
        echo "Stopping $2..."
        podman stop -t "$GRACE" "$1"
    fi
}

TARGET="${1:-}"
case "$TARGET" in
    qwen) ;;
    inkling) ;;
    "")
        if running halogen-inkling; then
            TARGET=qwen
        elif running halogen-flash; then
            TARGET=inkling
        else
            TARGET=qwen
        fi
        ;;
    *)
        echo "Error: unknown model: $TARGET (usage: ./switch.sh [qwen|inkling])" >&2
        exit 1
        ;;
esac

stop_one halogen-flash "Qwen3.8-Flash-Next"
stop_one halogen-inkling "Inkling"

if [ "$TARGET" = inkling ]; then
    exec "$SCRIPT_DIR/run.sh" inkling
fi
exec "$SCRIPT_DIR/run.sh"
