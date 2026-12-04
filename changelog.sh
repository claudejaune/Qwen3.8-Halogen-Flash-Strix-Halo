#!/usr/bin/env bash
# changelog.sh — Rebuild CHANGELOG.md from the commit history.
#
# Every commit in the repository is read, its conventional prefix decides
# the section, and the file is rewritten whole — so the changelog can never
# drift from the history and nothing has to be remembered between releases.
# Run it after a batch of commits: ./changelog.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

log="$(mktemp)"
trap 'rm -f "$log"' EXIT
git log --no-merges --date=short --pretty='%ad%x1f%s' > "$log"
python3 - "$log" > CHANGELOG.md <<'PY'
import re
import sys

SECTIONS = [
    ("feat", "Added"),
    ("fix", "Fixed"),
    ("refactor", "Changed"),
    ("perf", "Changed"),
    ("docs", "Documentation"),
    ("test", "Tests"),
    ("ci", "Maintenance"),
    ("chore", "Maintenance"),
]
LABELS = {key: label for key, label in SECTIONS}
ORDER = {label: index for index, (_, label) in enumerate(SECTIONS)}
COMMIT = re.compile(r"^(?:#\d+ )?(?:(feat|fix|refactor|perf|docs|test|ci|chore))(?:\([^)]*\))?: (.+)$")

days = {}
for line in open(sys.argv[1]):
    line = line.rstrip("\n")
    if "\x1f" not in line:
        continue
    day, subject = line.split("\x1f", 1)
    match = COMMIT.match(subject)
    label = LABELS[match.group(1)] if match else "Other"
    text = match.group(2) if match else subject
    days.setdefault(day, {}).setdefault(label, []).append(text)

print("# Changelog")
print()
print("All notable changes are generated from the commit history by ./changelog.sh.")
for day in sorted(days, reverse=True):
    print()
    print(f"## {day}")
    sections = days[day]
    for label in sorted(sections, key=lambda name: ORDER.get(name, 99)):
        print()
        print(f"### {label}")
        for text in sections[label]:
            print(f"- {text}")
PY

echo "CHANGELOG.md rebuilt: $(grep -c '^- ' CHANGELOG.md) entries, $(grep -c '^## ' CHANGELOG.md) days."
