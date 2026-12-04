#!/usr/bin/env bash
# hfs-gate.sh — Answer "/halogen" and "hfs" commands before the model sees them.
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
# shellcheck source=../../lib/common.sh
. "$ROOT/lib/common.sh"
model_list="$(IFS='|'; printf '%s' "${MODEL_KEYS[*]}")"
first_model="${MODEL_KEYS[0]}"

input=$(cat)
prompt=$(printf '%s' "$input" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("prompt",""))' 2>/dev/null)
prompt="${prompt#"${prompt%%[![:space:]]*}"}"
case "$prompt" in
    hfs|hfs[[:space:]]*)         cmd="${prompt#hfs}" ;;
    /halogen|/halogen[[:space:]]*) cmd="${prompt#/halogen}" ;;
    /halogen:halogen|/halogen:halogen[[:space:]]*) cmd="${prompt#/halogen:halogen}" ;;
    /halogen:*)                  cmd="${prompt#/halogen:}" ;;
    *) exit 0 ;;
esac
cmd="${cmd#"${cmd%%[![:space:]]*}"}"

usage="Commands:

  /halogen                    what runs now: model, port, context, speed
  /halogen status             the same, explicitly

  /halogen start              start the model and wait until it answers
  /halogen stop               stop the running model
  /halogen restart            stop and start again; new settings apply
  /halogen use <model>        switch to an installed model
  /halogen delete <model> [confirm]
                              remove a model's files; confirm skips the prompt

  /halogen models             Peonist AI models on Hugging Face
  /halogen installed          models downloaded to this machine
  /halogen init               check this machine, set up if missing
  /halogen help               this list

  <model> is one of: ${MODEL_KEYS[*]}
  Short form: hfs <command> works the same way
Example: /halogen use ${MODEL_KEYS[1]:-$first_model}"

case "$cmd" in
    ""|status)
        if [ ! -f "$ROOT/config.env" ]; then
            out="Halogen Flash is not set up on this machine yet. Run /halogen init to check what is missing."
        else
            out=$("$ROOT/status.sh" 2>&1)
        fi ;;
    start|run)  out=$("$ROOT/swap.sh" "$first_model" 2>&1) ;;
    use*)       set -- $cmd; shift; out=$("$ROOT/use.sh" "$@" 2>&1) ;;
    stop)       out=$("$ROOT/stop.sh" 2>&1) ;;
    restart|reload)
        cur="$first_model"
        for key in "${MODEL_KEYS[@]}"; do
            declare -n candidate="MODEL_CONTAINER_$key"
            if podman_container_running "$candidate"; then
                cur="$key"
                unset -n candidate
                break
            fi
            unset -n candidate
        done
        declare -n cur_label="MODEL_LABEL_$cur"
        # Detached on purpose: the restart outlives this chat, because the
        # model answering here goes down with it and returns minutes later.
        setsid nohup "$ROOT/swap.sh" "$cur" </dev/null >>"${HFS_RESTART_LOG:-$ROOT/restart.log}" 2>&1 &
        out="Restarting $cur_label so it picks up the new settings. The model answers again in a few minutes; /halogen status shows when it is back. This chat waits until then."
        unset -n cur_label
        ;;
    models)     out=$("$ROOT/models.sh" 2>&1) ;;
    installed)  out=$("$ROOT/installed.sh" 2>&1) ;;
    init)       out=$("$ROOT/init.sh" 2>&1) ;;
    delete*)    set -- $cmd; shift; out=$("$ROOT/delete.sh" "$@" 2>&1) ;;
    help)       out="$usage" ;;
    *) out="Unknown command: $cmd
$usage" ;;
esac
printf '%s' "$out" | python3 -c 'import json,sys; msg=sys.stdin.read().strip() or "(no output)"; print(json.dumps({"decision":"block","reason":msg,"suppressOriginalPrompt":True}))'
