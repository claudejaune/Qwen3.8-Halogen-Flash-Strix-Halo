#!/usr/bin/env bash
# tests/run-tests.sh — Checks the Halogen Flash scripts without touching the
# server. Every test is read-only: nothing here starts, stops, or switches a
# model. Pass --online to also check the Hugging Face listing.
#
# Usage: ./tests/run-tests.sh [--online]
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../lib/common.sh
. "$ROOT/lib/common.sh"

pass=0
fail=0

ok()  { echo "ok   $1"; pass=$((pass + 1)); }
bad() { echo "FAIL $1"; fail=$((fail + 1)); }

# check <name> <expected-substring> <command...>
check() {
    local name="$1" want="$2"
    shift 2
    local out
    out=$("$@" 2>&1)
    if printf '%s' "$out" | grep -qF "$want"; then
        ok "$name"
    else
        bad "$name — expected to contain: $want"
        printf '%s\n' "$out" | sed 's/^/       | /'
    fi
}

# check_rc <name> <expected-code> <command...>
check_rc() {
    local name="$1" want="$2"
    shift 2
    "$@" >/dev/null 2>&1
    local rc=$?
    if [ "$rc" -eq "$want" ]; then
        ok "$name"
    else
        bad "$name — expected exit $want, got $rc"
    fi
}

echo "== syntax"
for f in "$ROOT"/*.sh "$ROOT/lib/common.sh" "$ROOT/.claude/hooks/hfs-gate.sh" "$SCRIPT_DIR/run-tests.sh"; do
    check_rc "bash -n ${f#"$ROOT"/}" 0 bash -n "$f"
done

echo "== registry (single source of truth)"
if [ "${#MODEL_KEYS[@]}" -ge 1 ]; then
    ok "MODEL_KEYS lists ${#MODEL_KEYS[@]} models"
else
    bad "MODEL_KEYS is empty"
fi
for key in "${MODEL_KEYS[@]}"; do
    declare -n c="MODEL_CONTAINER_$key"
    declare -n l="MODEL_LABEL_$key"
    [ -n "$c" ] && ok "container for $key: $c" || bad "container for $key is empty"
    [ -n "$l" ] && ok "label for $key: $l" || bad "label for $key is empty"
    [ -n "$(model_dir "$key")" ] && ok "folder for $key resolves" || bad "folder for $key is empty"
    drift="$(model_dir_check "$key")"
    [ -z "$drift" ] && ok "no drift for $key" || bad "drift for $key: $drift"
    unset -n c l
done

echo "== config reading"
if [ -f "$ROOT/config.env" ]; then
    want_port="$(grep -m1 '^PORT=' "$ROOT/config.env" | cut -d= -f2-)"
    [ "$(server_setting PORT)" = "$want_port" ] && ok "port comes from config.env" || bad "port does not match config.env"
else
    [ -z "$(server_setting PORT)" ] && ok "no config.env means no port (no guessing)" || bad "port invented without config.env"
fi

echo "== error paths (nothing is started or stopped)"
check "swap.sh rejects an unknown model" "unknown model" "$ROOT/swap.sh" nosuchmodel
check_rc "swap.sh unknown exits 1" 1 "$ROOT/swap.sh" nosuchmodel
check "use.sh rejects an unknown model" "Unknown model" "$ROOT/use.sh" nosuchmodel
check_rc "use.sh unknown exits 1" 1 "$ROOT/use.sh" nosuchmodel
check "delete.sh without a name shows usage" "Usage:" "$ROOT/delete.sh"
check_rc "delete.sh without a name exits 1" 1 "$ROOT/delete.sh"
check "delete.sh rejects an unknown model" "Usage:" "$ROOT/delete.sh" nosuchmodel

echo "== gate (answers without a model)"
gate_out=$(printf '{"prompt":"hello there"}' | "$ROOT/.claude/hooks/hfs-gate.sh")
[ -z "$gate_out" ] && ok "an ordinary prompt passes through" || bad "ordinary prompt was blocked: $gate_out"
check "gate help lists the commands" "Commands:" bash -c "printf '{\"prompt\":\"/halogen help\"}' | '$ROOT/.claude/hooks/hfs-gate.sh'"
check "gate help names every model key" "${MODEL_KEYS[0]}" bash -c "printf '{\"prompt\":\"/halogen help\"}' | '$ROOT/.claude/hooks/hfs-gate.sh'"
check "gate help offers restart" "restart | reload" bash -c "printf '{\"prompt\":\"/halogen help\"}' | '$ROOT/.claude/hooks/hfs-gate.sh'"
check "gate rejects an unknown command" "Unknown command" bash -c "printf '{\"prompt\":\"/halogen nosuch\"}' | '$ROOT/.claude/hooks/hfs-gate.sh'"
check "the hfs shortcut works" "Commands:" bash -c "printf '{\"prompt\":\"hfs help\"}' | '$ROOT/.claude/hooks/hfs-gate.sh'"
check "the namespaced status form works" "Halogen Flash" bash -c "printf '{\"prompt\":\"/halogen:status\"}' | '$ROOT/.claude/hooks/hfs-gate.sh'"
check "the doubled legacy form still answers" "Commands:" bash -c "printf '{\"prompt\":\"/halogen:halogen help\"}' | '$ROOT/.claude/hooks/hfs-gate.sh'"

echo "== search service"
[ -n "$HFS_SEARCH_CONTAINER" ] && ok "search service has a name" || bad "search service name is empty"
if [ -n "$(server_setting PORT)" ]; then
    case "$(search_url)" in
        http://127.0.0.1:*) ok "search url follows the server's port" ;;
        *) bad "search url wrong: $(search_url)" ;;
    esac
else
    [ -z "$(search_url)" ] && ok "no config.env means no search url (no guessing)" || bad "search url invented without config.env"
fi
check "search.sh status reports" "Search service:" "$ROOT/search.sh" status
check "search.sh rejects an unknown action" "Usage:" bash -c "'$ROOT/search.sh' nosuch 2>&1"
check_rc "search.sh unknown exits 1" 1 bash -c "'$ROOT/search.sh' nosuch 2>&1"

echo "== read-only reports"
check "status.sh reports the server" "Halogen Flash" "$ROOT/status.sh"
check "installed.sh lists models" "Installed models:" "$ROOT/installed.sh"
check "init.sh runs the setup check" "setup check" "$ROOT/init.sh"

if [ "${1:-}" = "--online" ]; then
    echo "== online"
    check "models.sh lists the author's models" "on Hugging Face" "$ROOT/models.sh"
fi

echo
echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
