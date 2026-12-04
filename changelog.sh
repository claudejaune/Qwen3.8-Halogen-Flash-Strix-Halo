#!/usr/bin/env bash
# changelog.sh — Regenerate CHANGELOG.md with git-cliff.
#
# The file is rebuilt whole from the conventional-commit history (cliff.toml
# decides the sections), so it can never drift and nothing is maintained by
# hand. Commits that change only the changelog are left out: that keeps a
# refresh stable — the refresh commit never asks the next one to describe it.
# Run it after a batch of commits; CI checks the file matches the history.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

git-cliff --exclude-path CHANGELOG.md -o CHANGELOG.md
echo "CHANGELOG.md rebuilt: $(grep -c '^- ' CHANGELOG.md) entries."
