#!/usr/bin/env bash
# hfs-gate.sh — Answer "/halogen" and "hfs" commands before the model sees them.
#
# Registered as a UserPromptSubmit hook in .claude/settings.json. Claude Code
# sends the submitted prompt to this script as JSON. A matching prompt runs the
# matching script here and its output is shown to the user without a model
# request, so the commands also work while the server is stopped or swapping.
# Any other prompt exits 0 and reaches the model untouched.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

input=$(cat)
prompt=$(printf '%s' "$input" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("prompt",""))' 2>/dev/null)
prompt="${prompt#"${prompt%%[![:space:]]*}"}"
case "$prompt" in
    hfs|hfs[[:space:]]*)         cmd="${prompt#hfs}" ;;
    /halogen|/halogen[[:space:]]*) cmd="${prompt#/halogen}" ;;
    *) exit 0 ;;
esac
cmd="${cmd#"${cmd%%[![:space:]]*}"}"

usage="Commands: status (what runs now), start (start Qwen), use qwen|inkling (switch to an installed model), stop (stop the server), models (list Peonist AI models on Hugging Face), installed (models on this machine), delete qwen|inkling (remove a model, asks to confirm), init (check a new setup). Example: /halogen use inkling"

case "$cmd" in
    ""|status)
        if [ ! -f "$ROOT/config.env" ]; then
            out="Halogen Flash is not set up on this machine yet. Run /halogen init to check what is missing."
        else
            out=$("$ROOT/swap.sh" 2>&1)
        fi ;;
    start)      out=$("$ROOT/swap.sh" qwen 2>&1) ;;
    use*)       set -- $cmd; shift; out=$("$ROOT/use.sh" "$@" 2>&1) ;;
    stop)       out=$("$ROOT/stop.sh" 2>&1) ;;
    models)     out=$("$ROOT/models.sh" 2>&1) ;;
    installed)  out=$("$ROOT/installed.sh" 2>&1) ;;
    init)       out=$("$ROOT/init.sh" 2>&1) ;;
    delete*)    set -- $cmd; shift; out=$("$ROOT/delete.sh" "$@" 2>&1) ;;
    help)       out="$usage" ;;
    *) out="Unknown command: $cmd
$usage" ;;
esac
printf '%s' "$out" | python3 -c 'import json,sys; msg=sys.stdin.read().strip() or "(no output)"; print(json.dumps({"decision":"block","reason":msg,"suppressOriginalPrompt":True}))'
