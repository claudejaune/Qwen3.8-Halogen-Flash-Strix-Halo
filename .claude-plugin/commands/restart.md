---
description: Restart the server so it picks up new settings
order: 22
aliases: reload
---

A hook normally answers this before it reaches you. If you see it, run the restart detached so your own answer survives the model going down: `setsid nohup "$HALOGEN_REPO_DIR/use.sh" <model> --force </dev/null >/dev/null 2>&1 &` (the model running now, see `"$HALOGEN_REPO_DIR/status.sh"`). It stops the model, starts it again detached, restarts the search service on the way, and the model answers again in a few minutes; `/halogen status` shows when it is back. If HALOGEN_REPO_DIR is unset, ask the user for the Halogen Flash repo folder and use it in its place.
