---
description: Switch the server to another installed model
argument-hint: [qwen|inkling]
order: 23
---

A hook normally answers this before it reaches you. If you see it, run "$HALOGEN_REPO_DIR/use.sh $ARGUMENTS" with a 600000 ms timeout, report the "Live: ..." line, and remind the user to pick the matching row in /model. If HALOGEN_REPO_DIR is unset, ask the user for the Halogen Flash repo folder and use it in its place.
