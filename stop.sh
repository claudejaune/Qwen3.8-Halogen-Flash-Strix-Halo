#!/usr/bin/env bash
# stop.sh — Stop the running halogen-flash container.
#
# Plain podman stop with a grace period: the engine finishes writing the last
# turn's KV rows to the disk tier on SIGTERM (usually well under a second;
# give it a minute rather than lose that turn). A container either exists or
# it does not — there is no host-wide process fallback, and no other server
# on this machine can be confused with this one.
set -euo pipefail

GRACE=60

have() { command -v "$1" &>/dev/null; }

if ! have podman; then
    echo "Error: podman not found." >&2
    exit 1
fi

found=0
for name in halogen-flash halogen-inkling; do
    if podman ps --format '{{.Names}}' 2>/dev/null | grep -qx "$name"; then
        found=1
        if [ "$name" = halogen-inkling ]; then
            echo "Stopping Inkling..."
        else
            echo "Stopping Halogen Flash..."
        fi
        podman stop -t "$GRACE" "$name"
    fi
done

if [ "$found" -eq 0 ]; then
    echo "No halogen container found (names: halogen-flash, halogen-inkling)."
    exit 0
fi
echo "Stopped."
