#!/usr/bin/env bash
# init.sh — Check this machine for Halogen Flash and name the next step.
#
# For a first-time user: checks the tools, the settings file, the model, and
# the server, then names the one command to run next. The only file it may
# change is Claude Code's own settings, and only to point them at this
# server — everything else it just reports.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

PORT="$(server_setting PORT)"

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

first_key="${MODEL_KEYS[0]}"
declare -n first_label="MODEL_LABEL_$first_key"
first_dir="$(model_dir "$first_key")"
model_missing=0
if [ -d "$first_dir" ]; then
    echo "OK: $first_label is installed in $first_dir."
else
    echo "No model installed yet. $first_label is the best model today; ./setup.sh downloads it (~110 GiB)."
    model_missing=1
    ready=0
fi

server_up=0
running_model_key >/dev/null && server_up=1
if [ "$server_up" -eq 1 ]; then
    echo "OK: the server answers. Details: /halogen status"
else
    echo "The server is not running. Start it with: /halogen start"
fi

if [ "$server_up" -eq 1 ]; then
    # Pointing Claude Code at the server is part of setup, so init does it:
    # claude-config.sh adds only what is missing, keeps a backup, and says
    # so. With the server down it cannot learn the model name, so the hint
    # waits for a running server.
    "$SCRIPT_DIR/claude-config.sh" || true
elif [ -z "${ANTHROPIC_BASE_URL:-}" ] && [ -n "$PORT" ]; then
    echo "To run Claude Code on this server: start it, then run ./claude-config.sh once — it writes the address and key into Claude Code's settings."
fi

if [ "$ready" -eq 1 ]; then
    echo "Everything is ready. /halogen status shows the server."
elif [ "$server_up" -eq 0 ] && have podman && have curl && have python3; then
    # Setup is incomplete and the tools are here: run ./setup.sh detached.
    # It answers its own prompts with their defaults on EOF stdin.
    if pgrep -f "$SCRIPT_DIR/setup.sh" >/dev/null 2>&1; then
        echo "Setup is already running. Watch: /halogen status"
    else
        setsid nohup "$SCRIPT_DIR/setup.sh" </dev/null >"$SCRIPT_DIR/setup.log" 2>&1 &
        if [ "$model_missing" -eq 1 ]; then
            echo "Starting the download of $first_label (~110 GiB) in the background."
        else
            echo "Starting ./setup.sh in the background: it writes config.env with default answers."
        fi
        echo "It keeps running after this answer. Watch: /halogen status"
        echo "When it is done, start the server: /halogen start"
    fi
else
    echo "Fix the lines above, then run /halogen init again."
fi
