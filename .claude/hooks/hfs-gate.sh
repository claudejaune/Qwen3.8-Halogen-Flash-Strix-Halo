#!/usr/bin/env bash
# hfs-gate.sh — Answer "/halogen" commands before the model sees them.
#
# Registered as a UserPromptSubmit hook in .claude/settings.json. Claude Code
# sends the submitted prompt to this script as JSON. A matching prompt runs the
# matching script here and its output is shown to the user without a model
# request, so the commands also work while the server is stopped or swapping.
# Any other prompt exits 0 and reaches the model untouched.
set -uo pipefail

# When installed as a plugin, the scripts run from the plugin's own copy;
# HALOGEN_REPO_DIR (written by ./claude-config.sh) points at the real repo.
ROOT="${HALOGEN_REPO_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
if [ ! -f "$ROOT/lib/common.sh" ]; then
    printf '%s' "The recorded Halogen Flash folder is missing: $ROOT. Run /halogen init from the repo folder." | python3 -c 'import json,sys; msg=sys.stdin.read().strip() or "(no output)"; print(json.dumps({"decision":"block","reason":msg,"suppressOriginalPrompt":True}))'
    exit 0
fi
# shellcheck source=../../lib/common.sh
. "$ROOT/lib/common.sh"
first_model="${MODEL_KEYS[0]}"

input=$(cat)
prompt=$(printf '%s' "$input" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("prompt",""))' 2>/dev/null)
prompt="${prompt#"${prompt%%[![:space:]]*}"}"
prompt="${prompt%"${prompt##*[![:space:]]}"}"
case "$prompt" in
    /halogen|/halogen[[:space:]]*) cmd="${prompt#/halogen}" ;;
    /halogen:*)                  cmd="${prompt#/halogen:}" ;;
    *) exit 0 ;;
esac
cmd="${cmd#"${cmd%%[![:space:]]*}"}"
# Word splitting when a command takes arguments is deliberate: "use qwen
# --force" must become three arguments. Globbing stays off so a stray "*"
# reaches the scripts as itself and meets the registry, not the filesystem.
set -f

case "$cmd" in
    ""|status)
        if [ ! -f "$ROOT/config.env" ]; then
            out="Halogen Flash is not set up on this machine yet. Run /halogen init to check what is missing."
        else
            out=$("$ROOT/status.sh" 2>&1)
        fi ;;
    start|run)  out=$("$ROOT/use.sh" "$first_model" 2>&1) ;;
    use|use[[:space:]]*)
                set -- $cmd; shift; out=$("$ROOT/use.sh" "$@" 2>&1) ;;
    stop)       out=$("$ROOT/stop.sh" 2>&1) ;;
    restart|reload)
        cur="$(running_model_key)" || cur="$first_model"
        declare -n cur_label="MODEL_LABEL_$cur"
        # Detached on purpose: the restart outlives this chat, because the
        # model answering here goes down with it and returns minutes later.
        setsid nohup "$ROOT/use.sh" "$cur" --force </dev/null >>"${HFS_RESTART_LOG:-$ROOT/restart.log}" 2>&1 &
        out="Restarting $cur_label so it picks up the new settings. The model answers again in a few minutes; /halogen status shows when it is back."
        unset -n cur_label
        ;;
    models)     out=$("$ROOT/models.sh" 2>&1) ;;
    installed)  out=$("$ROOT/installed.sh" 2>&1) ;;
    init)       out=$("$ROOT/init.sh" 2>&1) ;;
    delete|delete[[:space:]]*)
                set -- $cmd; shift; out=$("$ROOT/delete.sh" "$@" 2>&1) ;;
    help)       out=$("$ROOT/help.sh" 2>&1) ;;
    *) out="Unknown command: $cmd
$("$ROOT/help.sh" 2>&1)" ;;
esac
printf '%s' "$out" | python3 -c 'import json,sys; msg=sys.stdin.read().strip() or "(no output)"; print(json.dumps({"decision":"block","reason":msg,"suppressOriginalPrompt":True}))'
