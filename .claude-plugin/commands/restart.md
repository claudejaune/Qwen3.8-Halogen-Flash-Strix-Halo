---
description: Restart the server so it picks up new settings
order: 22
aliases: reload
---

A hook normally answers this before it reaches you. If you see it, the restart cannot run through you — the model answering here goes down with the server. Tell the user to run it from a terminal instead: `"$HALOGEN_REPO_DIR/use.sh" <model> --force` (the model running now, see `"$HALOGEN_REPO_DIR/status.sh"`). It stops the model, starts it again detached, restarts the search service on the way, and prints "Live: ..." when the model answers; `/halogen status` shows the same.
