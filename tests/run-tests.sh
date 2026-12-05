#!/usr/bin/env bash
# tests/run-tests.sh — Checks the Halogen Flash scripts without touching the
# server. Read-only scripts run as themselves; the start/stop/switch paths
# run against the stand-in podman and curl in tests/fakebin, so the real
# server never notices the tests. Pass --online to also check the Hugging
# Face listing.
#
# Usage: ./tests/run-tests.sh [--online]
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../lib/common.sh
. "$ROOT/lib/common.sh"

SANDBOX="$(mktemp -d)"
trap 'rm -rf "$SANDBOX"' EXIT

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
    declare -n i="MODEL_IMAGE_$key"
    [ -n "$c" ] && ok "container for $key: $c" || bad "container for $key is empty"
    [ -n "$l" ] && ok "label for $key: $l" || bad "label for $key is empty"
    [ -n "$(model_dir "$key")" ] && ok "folder for $key resolves" || bad "folder for $key is empty"
    is_model_key "$key" && ok "$key is a known model key" || bad "$key is not recognized"
    unset -n c l i
done
is_model_key nosuchmodel && bad "an invented key was accepted" || ok "an invented key is rejected"

echo "== config reading"
if [ -f "$ROOT/config.env" ]; then
    want_port="$(grep -m1 '^PORT=' "$ROOT/config.env" | cut -d= -f2-)"
    [ "$(server_setting PORT)" = "$want_port" ] && ok "port comes from config.env" || bad "port does not match config.env"
else
    [ -z "$(server_setting PORT)" ] && ok "no config.env means no port (no guessing)" || bad "port invented without config.env"
fi

echo "== machine-level config fallback"
FALLBACK_HOME="$SANDBOX/fbhome"
mkdir -p "$FALLBACK_HOME/.config/halogen-flash" "$SANDBOX/nocfg/lib"
cp "$ROOT/lib/common.sh" "$SANDBOX/nocfg/lib/"
printf 'PORT=7777\n' > "$FALLBACK_HOME/.config/halogen-flash/config.env"
fb_port=$(HOME="$FALLBACK_HOME" bash -c ". '$SANDBOX/nocfg/lib/common.sh'; server_setting PORT")
[ "$fb_port" = "7777" ] && ok "server_setting falls back to the machine config" || bad "fallback port wrong: $fb_port"

echo "== error paths (nothing is started or stopped)"
check "run.sh rejects an unknown argument" "unknown argument" "$ROOT/run.sh" nosuchmodel
check_rc "run.sh unknown argument exits 1" 1 "$ROOT/run.sh" nosuchmodel
check "use.sh rejects an unknown model" "Unknown model" "$ROOT/use.sh" nosuchmodel
check_rc "use.sh unknown exits 1" 1 "$ROOT/use.sh" nosuchmodel
check "delete.sh without a name shows usage" "Usage:" "$ROOT/delete.sh"
check_rc "delete.sh without a name exits 1" 1 "$ROOT/delete.sh"
check "delete.sh rejects an unknown model" "Usage:" "$ROOT/delete.sh" nosuchmodel

echo "== gate (answers without a model)"
gate_out=$(printf '{"prompt":"hello there"}' | "$ROOT/.claude/hooks/hfs-gate.sh")
[ -z "$gate_out" ] && ok "an ordinary prompt passes through" || bad "ordinary prompt was blocked: $gate_out"
check "gate help lists the commands" "Commands:" bash -c "printf '{\"prompt\":\"/halogen help\"}' | '$ROOT/.claude/hooks/hfs-gate.sh'"
help_gate_out=$(bash -c "printf '{\"prompt\":\"/halogen help\"}' | '$ROOT/.claude/hooks/hfs-gate.sh'")
for key in "${MODEL_KEYS[@]}"; do
    printf '%s' "$help_gate_out" | grep -q "$key" && ok "gate help names the model key $key" || bad "gate help omits $key"
done
check "gate help offers restart" "/halogen restart" bash -c "printf '{\"prompt\":\"/halogen help\"}' | '$ROOT/.claude/hooks/hfs-gate.sh'"
check "gate help shows argument levels" "[confirm]" bash -c "printf '{\"prompt\":\"/halogen help\"}' | '$ROOT/.claude/hooks/hfs-gate.sh'"

echo "== help generator"
help_out="$("$ROOT/help.sh")"
missing=""
for f in "$ROOT"/.claude-plugin/commands/*.md; do
    stem="$(basename "$f" .md)"
    printf '%s' "$help_out" | grep -q "/halogen $stem" || missing="$missing $stem"
done
[ -z "$missing" ] && ok "help lists every command file" || bad "help is missing:$missing"
check "help shows aliases" "(reload)" "$ROOT/help.sh"
check "help shows argument hints" "[confirm]" "$ROOT/help.sh"
check "gate rejects an unknown command" "Unknown command" bash -c "printf '{\"prompt\":\"/halogen nosuch\"}' | '$ROOT/.claude/hooks/hfs-gate.sh'"
check "gate passes a wildcard as a plain name" "Unknown model" bash -c "printf '{\"prompt\":\"/halogen use *\"}' | '$ROOT/.claude/hooks/hfs-gate.sh'"
check "the namespaced status form works" "Halogen Flash" bash -c "printf '{\"prompt\":\"/halogen:status\"}' | '$ROOT/.claude/hooks/hfs-gate.sh'"
colon_out=$(bash -c "printf '{\"prompt\":\"/halogen:help\"}' | '$ROOT/.claude/hooks/hfs-gate.sh'")
space_out=$(bash -c "printf '{\"prompt\":\"/halogen help\"}' | '$ROOT/.claude/hooks/hfs-gate.sh'")
[ "$colon_out" = "$space_out" ] && ok "colon and space forms answer identically" || bad "colon and space forms differ"
hfs_out=$(printf '{"prompt":"hfs help"}' | "$ROOT/.claude/hooks/hfs-gate.sh")
[ -z "$hfs_out" ] && ok "hfs is no longer intercepted" || bad "hfs still intercepted a prompt"
check "the doubled legacy form is rejected" "Unknown command" bash -c "printf '{\"prompt\":\"/halogen:halogen help\"}' | '$ROOT/.claude/hooks/hfs-gate.sh'"
ts_spaced=$(bash -c "printf '{\"prompt\":\"/halogen help \"}' | '$ROOT/.claude/hooks/hfs-gate.sh'")
ts_plain=$(bash -c "printf '{\"prompt\":\"/halogen help\"}' | '$ROOT/.claude/hooks/hfs-gate.sh'")
[ "$ts_spaced" = "$ts_plain" ] && ok "a trailing space does not break a command" || bad "a trailing space changed the answer"
stale_out=$(HALOGEN_REPO_DIR="$SANDBOX/does-not-exist" bash -c "printf '{\"prompt\":\"/halogen status\"}' | '$ROOT/.claude/hooks/hfs-gate.sh'")
printf '%s' "$stale_out" | grep -qF "folder is missing" && ok "a stale repo pointer is reported, not crashed on" || { bad "stale repo pointer crashed silently"; printf '%s\n' "$stale_out" | sed 's/^/       | /'; }
check "a word starting like use is rejected" "Unknown command" bash -c "printf '{\"prompt\":\"/halogen used\"}' | '$ROOT/.claude/hooks/hfs-gate.sh'"
check "a word starting like delete is rejected" "Unknown command" bash -c "printf '{\"prompt\":\"/halogen deleteX qwen\"}' | '$ROOT/.claude/hooks/hfs-gate.sh'"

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

echo "== lifecycle (stand-in podman and curl; the real server is untouched)"
FAKEBIN="$SCRIPT_DIR/fakebin"
# The scripts under test run from a copy of the repo so their side effects
# (settings folders, logs) land in the sandbox; config.env is copied so the
# scripts read the same settings they would at home.
REPO="$SANDBOX/repo"
mkdir -p "$REPO"
cp -r "$ROOT"/*.sh "$ROOT/lib" "$ROOT/.claude" "$ROOT/.claude-plugin" "$ROOT/config.env" "$REPO/"
export FAKE_PODMAN_STATE="$SANDBOX/state"
export FAKE_PODMAN_LOG="$SANDBOX/log"
fakes() { env PATH="$FAKEBIN:$PATH" "$@"; }
fake_reset() { : > "$FAKE_PODMAN_STATE"; : > "$FAKE_PODMAN_LOG"; }
fake_state() { printf '%s\n' "$@" > "$FAKE_PODMAN_STATE"; }

fake_reset; fake_state "halogen-flash running" "halogen-search running"
check "stop clears the search service first" "Stopping the search service" fakes "$REPO/stop.sh"
if grep -m1 '^podman stop' "$FAKE_PODMAN_LOG" | grep -q halogen-search; then
    ok "the search service goes down before the model"
else
    bad "the model was stopped first — podman would refuse and block"
fi
grep -q '^halogen-flash exited' "$FAKE_PODMAN_STATE" \
    && ok "the model stops once the dependent is gone" || bad "the model never stopped"

fake_reset; fake_state "halogen-flash exited"
check "stop clears a stopped leftover" "Removing stopped" fakes "$REPO/stop.sh"

fake_reset
check "stop with nothing running says so" "No running Halogen Flash" fakes "$REPO/stop.sh"

fake_reset; fake_state "halogen-flash running rm" "halogen-search running -"
check "use --force restarts the same model" "Live:" fakes env READY_TIMEOUT=60 "$REPO/use.sh" qwen --force
sleep 2
grep -q '^halogen-flash running' "$FAKE_PODMAN_STATE" \
    && ok "the model is up again" || bad "the model never came back"
grep -q '^halogen-search running' "$FAKE_PODMAN_STATE" \
    && ok "the search service comes back with it" || bad "the search service stayed down"

fake_reset
check "use gives up when the model never answers" "did not answer" \
    fakes env READY_TIMEOUT=2 FAKE_CURL_FAIL=1 "$REPO/use.sh" qwen --force
check_rc "use timeout exits 1" 1 \
    fakes env READY_TIMEOUT=2 FAKE_CURL_FAIL=1 "$REPO/use.sh" qwen --force

fake_reset; fake_state "halogen-flash running rm"
mkdir -p "$SANDBOX/home/models/halogen-inkling"
check "run.sh starts a second registry model" "Starting Inkling" \
    fakes env HOME="$SANDBOX/home" "$REPO/run.sh" inkling
grep -q '^halogen-flash ' "$FAKE_PODMAN_STATE" \
    && bad "the port was left contested" || ok "the running model leaves before the second starts"
grep -q '^halogen-inkling running' "$FAKE_PODMAN_STATE" \
    && ok "the second model is up" || bad "the second model never started"

fake_reset
mkdir -p "$SANDBOX/emptyhome"
check "run.sh refuses a model without weights" "weights are not in" \
    fakes env HOME="$SANDBOX/emptyhome" "$REPO/run.sh" inkling

fake_reset; fake_state "halogen-flash running rm"
check "use on the running model changes nothing" "already running" fakes "$REPO/use.sh" qwen
if grep -q '^podman stop' "$FAKE_PODMAN_LOG"; then
    bad "the no-op still stopped a container"
else
    ok "the no-op touches no container"
fi

fake_reset; fake_state "halogen-flash running rm"
restart_log="$SANDBOX/restart.log"
check "gate restart answers at once" "Restarting" \
    bash -c "printf '{\"prompt\":\"/halogen restart\"}' | HFS_RESTART_LOG='$restart_log' PATH='$FAKEBIN:$PATH' '$REPO/.claude/hooks/hfs-gate.sh'"
for _ in $(seq 20); do
    grep -q "Live:" "$restart_log" 2>/dev/null && break
    sleep 1
done
grep -q "Live:" "$restart_log" \
    && ok "the detached restart brings the model back" || bad "the detached restart never finished"

fake_reset
check "gate start waits for the model" "Live:" \
    bash -c "printf '{\"prompt\":\"/halogen start\"}' | PATH='$FAKEBIN:$PATH' '$REPO/.claude/hooks/hfs-gate.sh'"

printf '{"env":{"FOO":"bar"},"model":"something-else"}\n' > "$SANDBOX/settings.json"
check "claude-config points Claude at the server" "ANTHROPIC_BASE_URL" \
    fakes env CLAUDE_SETTINGS="$SANDBOX/settings.json" "$REPO/claude-config.sh"
grep -q '"FOO": "bar"' "$SANDBOX/settings.json" \
    && ok "claude-config keeps foreign keys" || bad "claude-config dropped foreign keys"
[ -f "$SANDBOX/settings.json.bak" ] && ok "claude-config keeps a backup" || bad "no backup was kept"
check "claude-config is idempotent" "Nothing changed" \
    fakes env CLAUDE_SETTINGS="$SANDBOX/settings.json" "$REPO/claude-config.sh"

fake_reset; fake_state "halogen-flash running"
check "init wires the Claude settings" "ANTHROPIC_BASE_URL" \
    fakes env CLAUDE_SETTINGS="$SANDBOX/settings-init.json" "$REPO/init.sh"
grep -q ANTHROPIC_BASE_URL "$SANDBOX/settings-init.json" \
    && ok "init wrote the Claude settings file" || bad "init left the Claude settings unwritten"

echo "== init with no config.env"
NOCONF="$SANDBOX/noconf"
mkdir -p "$NOCONF"
cp -r "$ROOT"/*.sh "$ROOT/lib" "$ROOT/.claude" "$ROOT/.claude-plugin" "$NOCONF/"
printf '#!/usr/bin/env bash\necho fake setup\n' > "$NOCONF/setup.sh"
chmod +x "$NOCONF/setup.sh"
fake_reset
mkdir -p "$SANDBOX/home/models/halogen-models"
noconf_out=$(fakes env HOME="$SANDBOX/home" CLAUDE_SETTINGS="$SANDBOX/settings-noconf.json" "$NOCONF/init.sh" 2>&1)
if printf '%s' "$noconf_out" | grep -qF "No config.env yet"; then
    ok "init names the missing config.env"
else
    bad "init did not report the missing config.env"
    printf '%s\n' "$noconf_out" | sed 's/^/       | /'
fi
if printf '%s' "$noconf_out" | grep -qF "110 GiB"; then
    bad "init promised a download although the model is installed"
else
    ok "init promises no download when the model is installed"
fi
fake_reset
check "init with no model announces the download" "110 GiB" \
    fakes env HOME="$SANDBOX/emptyhome" CLAUDE_SETTINGS="$SANDBOX/settings-noconf2.json" "$NOCONF/init.sh"

echo "== claude-config from a plugin cache copy"
CCOPY="$SANDBOX/cachehome/.claude/plugins/cache/ra/halogen/abc123"
mkdir -p "$CCOPY"
cp -r "$ROOT"/*.sh "$ROOT/lib" "$ROOT/.claude" "$ROOT/.claude-plugin" "$ROOT/config.env" "$CCOPY/"
fake_reset; fake_state "halogen-flash running"
check "claude-config from a cache copy still wires the server" "ANTHROPIC_BASE_URL" \
    fakes env HOME="$SANDBOX/cachehome" CLAUDE_SETTINGS="$SANDBOX/settings-cache.json" "$CCOPY/claude-config.sh"
if grep -q HALOGEN_REPO_DIR "$SANDBOX/settings-cache.json"; then
    bad "a cache copy recorded itself as the repo"
else
    ok "a cache copy does not record itself as the repo"
fi

echo "== live log"
fake_reset; fake_state "halogen-flash running rm"
check "log.sh follows the running model" "halogen-flash" fakes "$REPO/log.sh"
check "log.sh names the model it follows" "Following" fakes "$REPO/log.sh"
check "log.sh --all drops the tail limit" "fake engine line" fakes "$REPO/log.sh" --all
if fakes "$REPO/log.sh" 2>&1 | grep -q -- "--tail 50"; then
    ok "the default shows the last 50 lines first"
else
    bad "the default did not ask for the last 50 lines"
fi
if fakes "$REPO/log.sh" --all 2>&1 | grep -q -- "--tail"; then
    bad "--all still passed a tail limit"
else
    ok "--all starts from the first line"
fi
fake_reset
check "log.sh with no model running says so" "No model is running" fakes "$REPO/log.sh"
check_rc "log.sh with no model exits 1" 1 fakes "$REPO/log.sh"
check "log.sh rejects an unknown argument" "unknown argument" fakes "$REPO/log.sh" nosuch

echo "== read-only reports"
check "status.sh reports the server" "Halogen Flash" "$ROOT/status.sh"
check "installed.sh lists models" "models on this machine" "$ROOT/installed.sh"
check "init.sh runs the setup check" "setup check" env CLAUDE_SETTINGS="$SANDBOX/settings-check.json" "$ROOT/init.sh"

echo "== changelog generator (its own throwaway history)"
command -v git-cliff >/dev/null || { ok "git-cliff not installed here, skipping"; }
if command -v git-cliff >/dev/null; then
    CL="$SANDBOX/cl"
    mkdir -p "$CL"
    cp "$ROOT/changelog.sh" "$ROOT/cliff.toml" "$CL/"
    chmod +x "$CL/changelog.sh"
    git -C "$CL" init -q
    echo one > "$CL/a.txt"
    git -C "$CL" add a.txt
    git -C "$CL" -c user.email=t@t -c user.name=t commit -q -m "feat: first thing"
    check "changelog.sh compiles a fresh history" "first thing" bash -c "cd '$CL' && ./changelog.sh && cat CHANGELOG.md"
    echo two > "$CL/b.txt"
    git -C "$CL" add b.txt
    git -C "$CL" -c user.email=t@t -c user.name=t commit -q -m "fix: second thing"
    check "changelog.sh lists the new commit" "second thing" bash -c "cd '$CL' && ./changelog.sh && cat CHANGELOG.md"
    grep -q "first thing" "$CL/CHANGELOG.md" \
        && ok "the earlier entry survives the update" || bad "the earlier entry was lost"
    cp "$CL/CHANGELOG.md" "$CL/before"
    bash -c "cd '$CL' && ./changelog.sh" >/dev/null
    cmp -s "$CL/before" "$CL/CHANGELOG.md" \
        && ok "a rebuild without new commits is identical" || bad "the rebuild was not deterministic"
    echo three > "$CL/CHANGELOG.md"
    git -C "$CL" add CHANGELOG.md
    git -C "$CL" -c user.email=t@t -c user.name=t commit -q -m "docs: refresh the changelog"
    bash -c "cd '$CL' && ./changelog.sh" >/dev/null
    cmp -s "$CL/before" "$CL/CHANGELOG.md" \
        && ok "a changelog-only commit stays out of the changelog" || bad "the refresh listed itself"
fi

echo "== weights freshness (fake Hugging Face listing)"
WF="$SANDBOX/wf"
mkdir -p "$WF/models"
cp "$ROOT"/*.sh "$WF/"
cp -r "$ROOT/lib" "$WF/"
{ grep -v '^MODELS_DIR=' "$ROOT/config.env"; echo "MODELS_DIR=$WF/models"; } > "$WF/config.env"
wf_ck="$(selected_checkpoint "$(server_setting HALOGEN_CHECKPOINT)" "$WF/models")"
wf_files=()
while read -r f; do
    wf_files+=("$f")
done < <(quant_files "$wf_ck")
[ "$(server_setting HALOGEN_VISION_TOWER)" = "1" ] && wf_files+=("$HF_VISION_FILE")
tree="$SANDBOX/tree.json"
python3 - "$tree" "$WF/models" "${wf_files[@]}" <<'PY'
import json, os, sys
entries = []
for i, f in enumerate(sys.argv[3:]):
    size = 1024 * (i + 1)
    entries.append({"path": f, "lfs": {"size": size}})
    with open(os.path.join(sys.argv[2], f), "wb") as fh:
        fh.truncate(size)
json.dump(entries, open(sys.argv[1], "w"))
PY
wf_fresh() {
    env PATH="$FAKEBIN:$PATH" FAKE_TREE_FILE="$tree" \
        bash -c '. "$1/lib/common.sh"; weights_fresh' _ "$WF" 2>/dev/null
}
[ "$(wf_fresh)" = "current" ] && ok "matching sizes read as current" || bad "matching sizes: $(wf_fresh)"
truncate -s 2048 "$WF/models/$wf_ck"
[ "$(wf_fresh)" = "changed" ] && ok "a different size reads as changed" || bad "changed size: $(wf_fresh)"
[ -z "$(env PATH="$FAKEBIN:$PATH" FAKE_CURL_FAIL=1 bash -c '. "$1/lib/common.sh"; weights_fresh' _ "$WF" 2>/dev/null)" ] \
    && ok "an unreachable listing says nothing" || bad "offline freshness claimed something"
if "$ROOT/status.sh" | grep -q $'\033'; then
    bad "status colours a captured pipe"
else
    ok "status stays plain when captured"
fi
script -qec "'$ROOT/status.sh'" /dev/null > "$SANDBOX/pty.out" 2>&1
if grep -q $'\033' "$SANDBOX/pty.out"; then
    ok "status colours a real terminal"
else
    bad "status stayed colourless on a terminal"
fi

if [ "${1:-}" = "--online" ]; then
    echo "== online"
    check "models.sh lists the author's models" "on Hugging Face" "$ROOT/models.sh"
fi

echo
echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
