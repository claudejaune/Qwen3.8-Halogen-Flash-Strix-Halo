#!/usr/bin/env bash
# status.sh — Show which Halogen Flash model answers right now.
#
# Reads container names and labels from the model registry in lib/common.sh
# and asks the server which model it serves. Switching models is ./use.sh.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

hfs_init_colors

API_KEY="$(server_setting HALOGEN_API_KEY)"
PORT="$(server_setting PORT)"

name=""
label=""
if key="$(running_model_key)"; then
    declare -n running_container="MODEL_CONTAINER_$key"
    declare -n running_label="MODEL_LABEL_$key"
    name="$running_container"
    label="$running_label"
    unset -n running_container running_label
fi
if [ -z "$name" ]; then
    echo "Halogen Flash — ${C_YELLOW}not running${C_OFF}."
    if pgrep -f "$SCRIPT_DIR/setup.sh" >/dev/null 2>&1; then
        got="$(du -sh "$(model_dir "${MODEL_KEYS[0]}")" 2>/dev/null | cut -f1 || true)"
        echo "Setup is downloading now${got:+, $got on disk so far}. Watch again in a while."
    elif [ ! -f "$SCRIPT_DIR/config.env" ]; then
        declare -n first_label="MODEL_LABEL_${MODEL_KEYS[0]}"
        echo "Not set up on this machine yet. Run /halogen init to download the server and $first_label."
        unset -n first_label
    else
        echo "Start it: ./run.sh, or switch with ./use.sh ${MODEL_KEYS[0]}"
    fi
    exit 0
fi

status=$(podman ps --format '{{.Status}}' --filter "name=^${name}$")
version=$(podman inspect "$name" --format '{{range .Config.Env}}{{println .}}{{end}}' 2>/dev/null | sed -n 's/^HALOGEN_IMAGE_VERSION=//p')
echo "${C_BOLD}Halogen Flash${C_OFF} — $label ($status)"
printf '  %-12s%s\n' Version "${C_BOLD}${version:+$version · }port $PORT${C_OFF}"
# The server itself answers /health and /metrics: context, vision, slots,
# speed, token totals, KV cache. Everything here is read, never changed;
# a server that does not answer simply adds no lines.
HFS_PORT="$PORT" HFS_KEY="${API_KEY:-}" HFS_C_BOLD="$C_BOLD" HFS_C_GREEN="$C_GREEN" \
HFS_C_YELLOW="$C_YELLOW" HFS_C_RED="$C_RED" HFS_C_CYAN="$C_CYAN" HFS_C_MAGENTA="$C_MAGENTA" \
HFS_C_OFF="$C_OFF" python3 - <<'PYEOF' || true
import json, os, re, urllib.request
port, key = os.environ["HFS_PORT"], os.environ["HFS_KEY"]
B, G, Y, R, CY, M, OFF = (os.environ[f"HFS_C_{n}"]
                          for n in ("BOLD", "GREEN", "YELLOW", "RED", "CYAN", "MAGENTA", "OFF"))
def get(path):
    req = urllib.request.Request(f"http://127.0.0.1:{port}{path}",
                                 headers={"Authorization": f"Bearer {key}"})
    with urllib.request.urlopen(req, timeout=5) as r:
        return r.read().decode()
def c(col, text):
    return f"{col}{text}{OFF}" if col else text
def line(label, text):
    print(f"  {label:<12}{text}")
try:
    h = json.loads(get("/health"))
except Exception:
    raise SystemExit
m = {}
try:
    m = dict(re.findall(r"^(llamacpp:\S+) ([\d.e+]+)$", get("/metrics"), re.M))
except Exception:
    pass
vision = (h.get("vision") or {}).get("enabled")
ctx = h.get("context")
if ctx:
    line("Context", c(B, f"{ctx:,} tokens"
         + (f' · vision {"on" if vision else "off"}' if vision is not None else "")))
slots, inflight, queued = h.get("slots"), h.get("in_flight", 0), h.get("queued", 0)
if slots:
    line("Chats", c(Y if inflight or queued else G,
         f"{inflight} of {slots} in use" + (f" · {queued} waiting" if queued else "")))
gt, gs = m.get("llamacpp:tokens_predicted_total"), m.get("llamacpp:tokens_predicted_seconds_total")
if gt and gs and float(gs) > 0:
    line("Decode", f"{c(G, f'{float(gt) / float(gs):.1f}')} tok/s average since start")
pt, ps = m.get("llamacpp:prompt_tokens_total"), m.get("llamacpp:prompt_seconds_total")
if pt and gt and ps and float(ps) > 0:
    line("Served", f"{c(CY, f'{int(float(pt)):,}')} prompt at"
         f" {c(G, f'{float(pt) / float(ps):,.0f}')} tok/s"
         f" · {c(M, f'{int(float(gt)):,}')} generated")
kv, pool, used = h.get("kv_cache"), h.get("kv_pool_positions"), m.get("llamacpp:kv_cache_tokens")
if kv and pool:
    if used:
        pct = int(float(used)) * 100 // pool
        line("KV cache", c(G if pct < 70 else (Y if pct < 90 else R),
             f"{kv} · {int(float(used)):,} of {pool:,} positions ({pct}%)"))
    else:
        line("KV cache", c(G, f"{kv} · pool {pool:,} positions"))
PYEOF
fresh="$(weights_fresh 2>/dev/null)" || true
case "$fresh" in
    current) printf '  %-12s%s\n' Weights "${C_GREEN}current${C_OFF}${C_DIM} — matches the Hugging Face listing${C_OFF}" ;;
    changed) printf '  %-12s%s\n' Weights "${C_YELLOW}upstream files changed${C_OFF} — ./setup.sh re-checks and repairs" ;;
esac
if podman_container_running "$HFS_SEARCH_CONTAINER"; then
    printf '  %-12s%s\n' "Web search" "${C_GREEN}on${C_OFF} — the local service answers"
elif podman_container_exists "$HFS_SEARCH_CONTAINER"; then
    printf '  %-12s%s\n' "Web search" "${C_YELLOW}off${C_OFF} — stopped. Start it: ./search.sh start"
else
    printf '  %-12s%s\n' "Web search" "${C_YELLOW}off${C_OFF} — not set up: ./search.sh install"
fi
