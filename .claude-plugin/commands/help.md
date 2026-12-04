---
description: List all Halogen Flash commands with one line each
---

A hook normally answers this before it reaches you. If you see it, run "$HALOGEN_REPO_DIR/status.sh" only to learn the server state, then list:

    /halogen:status     what runs now: port, context, version
    /halogen:start      start the server and wait until it answers
    /halogen:stop       stop the running model
    /halogen:restart    stop and start again; new settings apply
    /halogen:use        switch to an installed model (qwen, inkling)
    /halogen:models     Peonist AI models on Hugging Face
    /halogen:installed  models on this machine
    /halogen:delete     remove a model (asks to confirm)
    /halogen:init       check this machine and set up if missing
    /halogen:help       this list
