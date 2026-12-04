#!/usr/bin/env bash
# init.sh — Check this machine for Halogen Flash and name the next step.
#
# For a first-time user: checks the tools, the settings file, the model, and
# the server, then names the one command to run next. Changes nothing.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

running() { have podman && podman ps --format '{{.Names}}' 2>/dev/null | grep -qx "$1"; }

PORT=8731
if [ -f "$SCRIPT_DIR/config.env" ]; then
    cfg_port=$(grep -m1 '^PORT=' "$SCRIPT_DIR/config.env" | cut -d= -f2- || true)
    PORT="${cfg_port:-8731}"
fi

ready=1
echo "Halogen Flash setup check:"

for tool in podman curl python3; do
    if have "$tool"; then
        echo "OK: $tool is installed."
    else
        echo "Missing: $tool. Install it first (README.md lists the install command)."
        ready=0
    fi
done

if [ -f "$SCRIPT_DIR/config.env" ]; then
    echo "OK: config.env is present."
else
    echo "No config.env yet. Run ./setup.sh to create it: it asks a few questions and sets the server key."
    ready=0
fi

qwen_dir="$(model_dir qwen)"
if [ -d "$qwen_dir" ]; then
    echo "OK: Qwen3.8-Flash-Next is installed in $qwen_dir."
else
    echo "No model installed yet. Qwen3.8-Flash-Next is the best model today; ./setup.sh downloads it (~110 GiB)."
    ready=0
fi

if running "$MODEL_CONTAINER_qwen" || running "$MODEL_CONTAINER_inkling"; then
    echo "OK: the server answers. Details: /halogen status"
else
    echo "The server is not running. Start it with: /halogen start"
fi

if [ -z "${ANTHROPIC_BASE_URL:-}" ]; then
    echo "To run Claude Code on this server: set ANTHROPIC_BASE_URL to http://127.0.0.1:$PORT and the key from config.env, then pick the model in /model."
fi

if [ "$ready" -eq 1 ]; then
    echo "Everything is ready. /halogen status shows the server."
else
    echo "Fix the lines above, then run /halogen init again."
fi
