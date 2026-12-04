---
description: Control the local Halogen Flash server; with no arguments, shows what runs now
argument-hint: [status|start|run|stop|restart|use|models|installed|delete|init|help]
---

A project hook normally answers this command from local scripts before it reaches you. You only see it when that hook is unavailable, so run the matching script yourself and report its output:

Act on "$ARGUMENTS":

- empty: run `./status.sh`. Present its output as the server status: whether Halogen Flash is running, which model it serves, context, version, port. If it reports the server is not running, say so and give the start commands. Never switch or start anything from this form.
- `start` or `run`: run `./use.sh qwen` with a 600000 ms timeout. It starts the configured model detached, waits until it answers, and prints "Live: ...". Report that line.
- `stop`: run `./stop.sh` with a 120000 ms timeout. Report its output, then tell the user to bring the server back with `/halogen start`.
- `restart` or `reload`: the restart cannot run through you — the model answering here goes down with the server. Tell the user to run `./use.sh <model> --force` (the running one, see `./status.sh`) from a terminal; it restarts everything in the right order and prints "Live: ..." when the model answers again.
- `use qwen` or `use inkling`: run `./use.sh <model>` with a 600000 ms timeout. The script checks the model is installed, stops the running one, starts the named one detached, and prints "Live: ..." once it answers. Report that line and remind the user to pick the matching row in /model so the session label matches the live model.
- `models`: run `./models.sh` and list the model ids it prints.
- `installed`: run `./installed.sh` and present its lines.
- `delete qwen` or `delete inkling`: run `./delete.sh $ARGUMENTS` and present its lines; never add `confirm` yourself — the user types it.
- `init`: run `./init.sh` and present its lines.
- `help` or anything unknown: list the commands above with one line each.
