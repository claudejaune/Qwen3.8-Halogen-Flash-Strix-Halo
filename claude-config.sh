#!/usr/bin/env bash
# claude-config.sh — Point Claude Code at this Halogen Flash server.
#
# Adds the Halogen keys to Claude Code's settings only where they are missing
# or different: the server address, its key, and the model names. Everything
# else in the settings file stays untouched, so an existing setup keeps its
# hooks, plugins, and themes. A second run changes nothing. Before a real
# change the previous file is kept as a backup.
#
# Usage: ./claude-config.sh
# The settings file defaults to ~/.claude/settings.json; set CLAUDE_SETTINGS
# to write somewhere else (tests do this).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

SETTINGS="${CLAUDE_SETTINGS:-$HOME/.claude/settings.json}"

PORT="$(server_setting PORT)"
API_KEY="$(server_setting HALOGEN_API_KEY)"
if [ -z "$PORT" ] || [ -z "$API_KEY" ]; then
    echo "Halogen Flash is not configured on this machine yet. Run ./setup.sh first."
    exit 1
fi

MODEL="$(server_setting HALOGEN_MODEL_ID)"
if [ -z "$MODEL" ]; then
    MODEL=$(curl -s -m 5 -H "Authorization: Bearer $API_KEY" "http://127.0.0.1:${PORT}/v1/models" \
        | python3 -c 'import json,sys; print(json.load(sys.stdin)["data"][0]["id"])' 2>/dev/null || true)
fi
if [ -z "$MODEL" ]; then
    echo "Can't tell which model the server answers with. Start it (./run.sh) and run ./claude-config.sh again."
    exit 1
fi

BASE_URL="http://127.0.0.1:${PORT}"

# A plugin cache copy is a throwaway checkout, not the repo: recording it
# would point every later run at that copy and its private config.env.
# Only the real repo records itself; a cache copy still updates the address,
# the key, and the model names.
REPO_RECORD="$SCRIPT_DIR"
case "$SCRIPT_DIR" in
    "$HOME/.claude/plugins/cache/"*) REPO_RECORD="" ;;
esac

python3 - "$SETTINGS" "$BASE_URL" "$API_KEY" "$MODEL" "$REPO_RECORD" <<'PY'
import json, os, shutil, sys

path, base_url, key, model, repo = sys.argv[1:6]
new_env = {
    "ANTHROPIC_BASE_URL": base_url,
    "ANTHROPIC_API_KEY": key,
    "ANTHROPIC_DEFAULT_SONNET_MODEL": model,
    "ANTHROPIC_DEFAULT_OPUS_MODEL": model,
    "ANTHROPIC_DEFAULT_HAIKU_MODEL": model,
}
if repo:
    new_env["HALOGEN_REPO_DIR"] = repo

try:
    with open(path) as f:
        data = json.load(f)
except FileNotFoundError:
    data = {}
except json.JSONDecodeError:
    print(f"Error: {path} is not valid JSON. Fix it first; nothing was changed.")
    sys.exit(1)

env = data.setdefault("env", {})
changes = []
for k, v in new_env.items():
    if env.get(k) != v:
        shown = "<the server key>" if k == "ANTHROPIC_API_KEY" else v
        changes.append(f"{k} = {shown}")
model_change = data.get("model") != model
if not changes and not model_change:
    print("Already configured for Halogen Flash. Nothing changed.")
    sys.exit(0)

if os.path.exists(path):
    backup = path + ".bak"
    shutil.copy2(path, backup)
    os.chmod(backup, 0o600)
    print(f"Backup: {backup}")
env.update(new_env)
data["model"] = model
dir_path = os.path.dirname(os.path.abspath(path))
os.makedirs(dir_path, exist_ok=True)
try:
    os.chmod(dir_path, 0o700)
except OSError:
    pass
tmp = path + ".tmp"
fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
os.replace(tmp, path)
for c in changes:
    print("Set:", c)
if model_change:
    print("Set: model =", model)
print("Claude Code will use Halogen Flash after it restarts.")
PY
