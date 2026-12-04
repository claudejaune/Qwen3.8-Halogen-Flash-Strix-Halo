#!/usr/bin/env bash
# stop.sh — Stop the running halogen-flash container.
#
# Plain podman stop with a grace period: the engine finishes writing the last
# turn's KV rows to the disk tier on SIGTERM (usually well under a second;
# give it a minute rather than lose that turn). A container either exists or
# it does not — there is no host-wide process fallback, and no other server
# on this machine can be confused with this one. Container names and labels
# come from the registry in lib/common.sh, so a model added there is
# stopped without touching this script.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

if ! have podman; then
    echo "Error: podman not found." >&2
    exit 1
fi

labels=""
for key in "${MODEL_KEYS[@]}"; do
    declare -n label="MODEL_LABEL_$key"
    labels="${labels:+$labels, }$label"
    unset -n label
done

# The search service borrows the model's network: podman refuses to stop a
# model while it lasts, so it goes first. It is rebuilt by the next start.
if podman_container_exists "$HFS_SEARCH_CONTAINER"; then
    if podman_container_running "$HFS_SEARCH_CONTAINER"; then
        echo "Stopping the search service..."
    fi
    search_down
fi

found=0
for key in "${MODEL_KEYS[@]}"; do
    declare -n container="MODEL_CONTAINER_$key"
    declare -n label="MODEL_LABEL_$key"
    if podman_container_running "$container"; then
        found=1
        echo "Stopping $label..."
        podman stop -t "$HFS_GRACE" "$container"
    elif podman_container_exists "$container"; then
        # A stopped leftover blocks ./run.sh (the name must be free);
        # ./run.sh itself points here, so clear it.
        found=1
        echo "Removing stopped $label..."
        podman rm "$container"
    fi
    unset -n container label
done

if [ "$found" -eq 0 ]; then
    echo "No running Halogen Flash found (models: $labels)."
    exit 0
fi
echo "Stopped."
