#!/usr/bin/env bash
# models.sh — List the models Peonist AI publishes on Hugging Face.
#
# Reads the public Hugging Face list for the author that owns the model this
# repo downloads (HF_REPO_ID in lib/common.sh). No running server is needed.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

AUTHOR="${HF_REPO_ID%%/*}"
API="https://huggingface.co/api/models?author=$AUTHOR"

data=$(curl -fsS -m 20 "$API") || err "Couldn't reach Hugging Face. Check your internet connection and run ./models.sh again."
printf '%s' "$data" | HF_AUTHOR="$AUTHOR" python3 -c 'import json,os,sys; d=json.load(sys.stdin); print("Models by %s on Hugging Face:" % os.environ["HF_AUTHOR"]); [print(" ", m["modelId"]) for m in d]'
