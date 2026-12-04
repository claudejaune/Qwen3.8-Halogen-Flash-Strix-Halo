#!/usr/bin/env bash
# search.sh — Give Halogen Flash's web search a search service of your own.
#
# Claude Code sends its built-in searches to Halogen Flash, and Halogen Flash
# answers them through a SearXNG service on this machine — queries go to your
# own search service and nowhere else. The service runs beside the server and
# shares its network, so nothing new is published to the machine.
#
# Usage: ./search.sh [status|install|start|stop|test]
#   status (default)  report the search service and the server's state
#   install           set the search service up and point Halogen Flash at it
#   start             start the search service again after a server restart
#   stop              stop the search service
#   test              run one live search through the server
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

SEARCH_DIR="$SCRIPT_DIR/search"
SEARCH_IMAGE="docker.io/searxng/searxng:latest"

have podman || err "podman is needed. Run ./setup.sh to install it."

# model_container — the running model's service name; nothing printed and
# exit 1 when no model runs.
model_container() {
    local key
    for key in "${MODEL_KEYS[@]}"; do
        declare -n candidate="MODEL_CONTAINER_$key"
        if podman_container_running "$candidate"; then
            printf '%s' "$candidate"
            unset -n candidate
            return 0
        fi
        unset -n candidate
    done
    return 1
}

# server_version — the running server's version; empty when none runs.
server_version() {
    local name
    name="$(model_container)" || return 0
    podman inspect "$name" --format '{{range .Config.Env}}{{println .}}{{end}}' 2>/dev/null \
        | sed -n 's/^HALOGEN_IMAGE_VERSION=//p'
}

# search_supported — the running server knows the search feature. A server
# that isn't running is given the benefit of the doubt: its version shows
# once it runs.
search_supported() {
    local ver
    ver="$(server_version)"
    [ -z "$ver" ] || image_tag_ge "$ver" "$HFS_SEARCH_MIN_VERSION"
}

# write_settings — the service's own settings, written once. The secret is
# random, made once, and stays on this machine. The port is not here: the
# service gets it from the environment at every start, so a port change in
# config.env is picked up without touching these files. Once the service
# has run, its own user owns the settings folder; podman unshare hands it
# back when the settings need rewriting.
write_settings() {
    local secret
    [ -f "$SEARCH_DIR/settings.yml" ] && return 0
    [ -n "$(search_port)" ] || err "No port in config.env. Run ./setup.sh first."
    if [ -d "$SEARCH_DIR" ] && [ ! -w "$SEARCH_DIR" ]; then
        podman rm -f "$HFS_SEARCH_CONTAINER" >/dev/null 2>&1 || true
        podman unshare rm -rf "$SEARCH_DIR"
    fi
    mkdir -p "$SEARCH_DIR"
    chmod 700 "$SEARCH_DIR" 2>/dev/null || true
    if [ ! -f "$SCRIPT_DIR/.search-secret" ]; then
        od -An -N32 -tx1 /dev/urandom | tr -d ' \n' > "$SCRIPT_DIR/.search-secret"
    fi
    chmod 600 "$SCRIPT_DIR/.search-secret"
    secret="$(cat "$SCRIPT_DIR/.search-secret")"
    cat > "$SEARCH_DIR/settings.yml" <<EOF
use_default_settings: true
general:
  instance_name: "Halogen Search"
server:
  secret_key: "$secret"
  limiter: false
search:
  formats:
    - html
    - json
EOF
    chmod 600 "$SEARCH_DIR/settings.yml" 2>/dev/null || true
}

# start_service — (re)starts the service beside the running server. The
# service belongs to the server's network, so it is rebuilt whenever the
# server restarts; the settings folder keeps everything that matters.
start_service() {
    local name
    if ! name="$(model_container)"; then
        echo "Halogen Flash is not running. Run ./run.sh, then ./search.sh start." >&2
        return 1
    fi
    if ! podman image exists "$SEARCH_IMAGE"; then
        echo "Downloading the search service (~100 MB)..."
    fi
    podman rm -f "$HFS_SEARCH_CONTAINER" >/dev/null 2>&1 || true
    podman run -d --name "$HFS_SEARCH_CONTAINER" \
        --network "container:$name" \
        -e "SEARXNG_PORT=$(search_port)" \
        -e "SEARXNG_BIND_ADDRESS=127.0.0.1" \
        -v "$SEARCH_DIR:/etc/searxng:z" \
        "$SEARCH_IMAGE" >/dev/null
    echo "Search service: up."
}

cmd_status() {
    local ver
    ver="$(server_version)"
    if [ -n "$ver" ] && ! image_tag_ge "$ver" "$HFS_SEARCH_MIN_VERSION"; then
        echo "Halogen Flash v$ver doesn't know about search yet. Update: ./refresh.sh --image latest"
        return 0
    fi
    if podman_container_running "$HFS_SEARCH_CONTAINER"; then
        echo "Search service: running."
    elif podman_container_exists "$HFS_SEARCH_CONTAINER"; then
        echo "Search service: stopped. Start it: ./search.sh start"
    else
        echo "Search service: not set up. Set it up: ./search.sh install"
    fi
    if search_configured; then
        echo "Halogen Flash is pointed at it: yes"
    else
        echo "Halogen Flash is pointed at it: no. Run ./search.sh install"
    fi
    if [ -z "$ver" ]; then
        echo "Halogen Flash: not running."
    else
        echo "Halogen Flash: v$ver. Check it answers searches: ./search.sh test"
    fi
}

cmd_install() {
    [ -f "$SCRIPT_DIR/config.env" ] || err "No config.env here. Run ./setup.sh first."
    local ver
    ver="$(server_version)"
    if [ -n "$ver" ] && ! image_tag_ge "$ver" "$HFS_SEARCH_MIN_VERSION"; then
        err "Halogen Flash v$ver doesn't know about search yet. Update: ./refresh.sh --image latest, then run ./search.sh install."
    fi
    write_settings
    local cur new pair
    cur="$(server_setting HALOGEN_EXTRA_ENV)"
    new=""
    for pair in $cur; do
        case "$pair" in HALOGEN_WEB_SEARCH_URL=*) continue ;; esac
        new="${new:+$new }$pair"
    done
    new="${new:+$new }HALOGEN_WEB_SEARCH_URL=$(search_url)"
    if [ "$cur" = "$new" ]; then
        echo "Already pointed at the search service. Nothing changed."
    else
        rewrite_config_key HALOGEN_EXTRA_ENV "$new" "$SCRIPT_DIR/config.env" >/dev/null
        echo "config.env: searches now go through the local service."
    fi
    if model_container >/dev/null; then
        start_service
        echo "Restart Halogen Flash to apply: ./stop.sh, then ./run.sh."
    else
        echo "Start the server: ./run.sh, then ./search.sh start."
    fi
}

cmd_test() {
    local key port model ver
    key="$(server_setting HALOGEN_API_KEY)"
    port="$(server_setting PORT)"
    [ -n "$port" ] || err "No config.env here. Run ./setup.sh first."
    ver="$(server_version)"
    [ -n "$ver" ] || err "Halogen Flash is not running. Run ./run.sh."
    image_tag_ge "$ver" "$HFS_SEARCH_MIN_VERSION" || err "Halogen Flash v$ver doesn't know about search yet. Update: ./refresh.sh --image latest, then restart."
    search_configured || err "Halogen Flash is not pointed at the service yet. Run ./search.sh install, then restart the server."
    podman_container_running "$HFS_SEARCH_CONTAINER" || err "The search service is stopped. Run ./search.sh start."
    model=$(curl -s -m 5 -H "Authorization: Bearer ${key:-none}" "http://127.0.0.1:${port}/v1/models" \
        | python3 -c 'import json,sys;print(json.load(sys.stdin)["data"][0]["id"])' 2>/dev/null) || true
    [ -n "$model" ] || err "The server did not answer. Check ./status.sh"
    curl -s -m 120 "http://127.0.0.1:${port}/v1/messages" \
        -H "Authorization: Bearer ${key:-none}" \
        -H "anthropic-version: 2023-06-01" \
        -H "content-type: application/json" \
        -d "{\"model\":\"$model\",\"max_tokens\":200,\"tools\":[{\"type\":\"web_search_20250305\",\"name\":\"WebSearch\"}],\"messages\":[{\"role\":\"user\",\"content\":\"Use WebSearch to find the title of https://duckduckgo.com. Answer in one line.\"}]}" \
        | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
except Exception:
    print("The server did not answer the search request."); sys.exit(1)
for b in d.get("content", []):
    if b.get("type") == "web_search_tool_result":
        c = b.get("content")
        if isinstance(c, dict):
            if c.get("error_code") == "unavailable":
                print("The server looked for the search service when it started and did not find it. Start the service while the model is still loading (./search.sh start), then restart the server: ./stop.sh, ./run.sh.")
            else:
                print("Search failed:", c.get("error_code", "?"))
            sys.exit(1)
        print("Search works:", len(c), "result(s).")
        sys.exit(0)
print("The server ran no search."); sys.exit(1)'
}

case "${1:-status}" in
    status)  cmd_status ;;
    install) cmd_install ;;
    start)   write_settings; start_service ;;
    stop)
        if podman_container_running "$HFS_SEARCH_CONTAINER"; then
            podman stop "$HFS_SEARCH_CONTAINER" >/dev/null
            echo "Search service: stopped."
        else
            echo "The search service is not running."
        fi
        ;;
    test)    cmd_test ;;
    *)       err "Usage: ./search.sh [status|install|start|stop|test]" ;;
esac
