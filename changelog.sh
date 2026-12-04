#!/usr/bin/env bash
# changelog.sh — Keep CHANGELOG.md current from the commit history.
#
# The file carries a marker naming the newest commit already listed. A run
# with nothing newer to add changes nothing at all; otherwise only the
# commits after the marker are read and merged into the day sections they
# belong to, so the file grows incrementally instead of being rebuilt from
# zero. A missing or unreachable marker (a fresh or hand-edited file)
# compiles the whole history once. Run it after a batch of commits.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

python3 - CHANGELOG.md <<'PY'
import os
import re
import subprocess
import sys

path = sys.argv[1]
existing = open(path).read() if os.path.exists(path) else ""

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
LABELS = dict(SECTIONS)
ORDER = {label: index for index, (_, label) in enumerate(SECTIONS)}
COMMIT = re.compile(r"^(?:#\d+ )?(feat|fix|refactor|perf|docs|test|ci|chore)(?:\([^)]*\))?: (.+)$")

def git(*args):
    return subprocess.run(("git",) + args, capture_output=True, text=True)

head = git("rev-parse", "HEAD").stdout.strip()
marker = re.search(r"<!-- changelog: ([0-9a-f]+) -->", existing)
if marker and marker.group(1) == head:
    print("CHANGELOG.md is up to date with the history.")
    raise SystemExit

days = {}
if marker and git("merge-base", "--is-ancestor", marker.group(1), "HEAD").returncode == 0:
    rng = marker.group(1) + ".."
else:
    rng = ""
    days = {}
    existing = ""

def parse(text):
    day = label = None
    for line in text.splitlines():
        m = re.match(r"^## (\d{4}-\d{2}-\d{2})$", line)
        if m:
            day = m.group(1)
            days.setdefault(day, {})
            continue
        m = re.match(r"^### (.+)$", line)
        if m and day:
            label = m.group(1)
            days[day].setdefault(label, [])
            continue
        m = re.match(r"^- (.*)$", line)
        if m and day and label:
            days[day][label].append(m.group(1))

parse(existing)

log_args = ["log", "--no-merges", "--date=short", "--pretty=%ad%x1f%s"]
if rng:
    log_args.append(rng)
# Commits that change nothing but the changelog are not changes to report,
# and leaving them out is what keeps a refresh stable: the refresh commit
# never asks the next refresh to describe it.
log_args += ["--", ".", ":(exclude)CHANGELOG.md"]
log = git(*log_args)
added = 0
for line in log.stdout.splitlines():
    if "\x1f" not in line:
        continue
    day, subject = line.split("\x1f", 1)
    match = COMMIT.match(subject)
    label = LABELS[match.group(1)] if match else "Other"
    text = match.group(2) if match else subject
    sections = days.setdefault(day, {})
    items = sections.setdefault(label, [])
    if text not in items:
        items.append(text)
        added += 1

if added == 0:
    print("CHANGELOG.md is up to date with the history.")
    raise SystemExit

out = ["# Changelog", "",
       "All notable changes are generated from the commit history by ./changelog.sh.",
       "", f"<!-- changelog: {head} -->"]
for day in sorted(days, reverse=True):
    out.append("")
    out.append(f"## {day}")
    sections = days[day]
    for label in sorted(sections, key=lambda name: ORDER.get(name, 99)):
        out.append("")
        out.append(f"### {label}")
        out.extend(f"- {text}" for text in sections[label])
open(path, "w").write("\n".join(out) + "\n")
print(f"CHANGELOG.md updated: {added} new entries, {len(days)} days in all.")
PY
