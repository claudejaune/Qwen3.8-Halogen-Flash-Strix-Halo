---
description: Delete a downloaded model (asks to confirm first)
argument-hint: [qwen|inkling] [confirm]
order: 32
---

A hook normally answers this before it reaches you. If you see it, run "$HALOGEN_REPO_DIR/delete.sh $ARGUMENTS" and present its lines; never add `confirm` yourself — the user types it. If HALOGEN_REPO_DIR is unset, ask the user for the Halogen Flash repo folder and use it in its place.
