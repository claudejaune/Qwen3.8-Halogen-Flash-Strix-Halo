---
description: Start the server and wait until the model answers
aliases: run
order: 20
---

A hook normally answers this before it reaches you. If you see it, run "$HALOGEN_REPO_DIR/use.sh" with the first model key from the registry in lib/common.sh (qwen today) with a 600000 ms timeout and report the "Live: ..." line it prints. If HALOGEN_REPO_DIR is unset, ask the user for the Halogen Flash repo folder and use it in its place.
