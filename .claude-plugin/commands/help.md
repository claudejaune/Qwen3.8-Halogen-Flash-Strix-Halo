---
description: List all Halogen Flash commands with one line each
---

A hook normally answers this before it reaches you. If you see it, run "$HALOGEN_REPO_DIR/status.sh" only to learn the server state, then list:

    /halogen                    what runs now: model, port, context, speed
    /halogen status             the same, explicitly

    /halogen start              start the model and wait until it answers
    /halogen stop               stop the running model
    /halogen restart            stop and start again; new settings apply
    /halogen use <model>        switch to an installed model
    /halogen delete <model> [confirm]
                                remove a model's files; confirm skips the prompt

    /halogen models             Peonist AI models on Hugging Face
    /halogen installed          models downloaded to this machine
    /halogen init               check this machine, set up if missing
    /halogen help               this list

    <model> is one of: qwen, inkling
    Short form: hfs <command> works the same way
