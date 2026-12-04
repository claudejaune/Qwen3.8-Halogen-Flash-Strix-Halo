#!/usr/bin/env bash
# run.sh — Start a registry model via halogen-flash-server using config.env.
# Runs in the foreground. Use stop.sh from another terminal to stop it.
#
# Usage: ./run.sh [model] [--log] [--lowvram]
#   model      a model from the registry in lib/common.sh; the first one
#              (Qwen3.8-Flash-Next) runs when no model is named
#   --log      also save everything the engine prints to logs/run-<timestamp>.log
#   --lowvram  use the 8-bit KV cache for this start, whatever model is configured
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"
CONFIG_FILE="$SCRIPT_DIR/config.env"
DOWNLOAD_REPO="peonist-ai/halogen-qwen3.8-flash-next"

# ── Arguments ────────────────────────────────────────────────────────────────
# A bare start runs the main model, tuned by config.env. Any other registry
# model starts from its own registry entry: image, context, and folder.
# --log duplicates everything the engine prints into logs/. Off by default:
# engine output is large and a normal start needs no record of it.
# --lowvram forces the 8-bit KV cache for this start. It never changes the
# model — the one named (or defaulted) here keeps running.
MODEL_KEY="${MODEL_KEYS[0]}"
LOG=false
LOWVRAM=false
for arg in "$@"; do
    case "$arg" in
        --log) LOG=true ;;
        --lowvram) LOWVRAM=true ;;
        *)
            if is_model_key "$arg"; then
                MODEL_KEY="$arg"
            else
                echo "Error: unknown argument: $arg (usage: ./run.sh [model] [--log] [--lowvram])" >&2
                exit 1
            fi
            ;;
    esac
done

if [[ ! -f "$CONFIG_FILE" ]]; then
    echo "Error: config.env not found. Run ./setup.sh first." >&2
    exit 1
fi

require_not_root
load_config "$CONFIG_FILE"
MODELS_DIR="${MODELS_DIR:-$(model_dir qwen)}"

# Validate required vars
for var in BIND_HOST PORT HALOGEN_IMAGE; do
    if [[ -z "${!var:-}" ]]; then
        echo "Error: $var not set in config.env. Re-run ./setup.sh." >&2
        exit 1
    fi
done

# Numeric vars — a hand-edited config must not pass garbage to the engine
for var in PORT HALOGEN_KV_SLOTS HALOGEN_KV_POOL_POSITIONS HALOGEN_CTX HALOGEN_KV8; do
    val="${!var:-}"
    if [[ -n "$val" && ! "$val" =~ ^[0-9]+$ ]]; then
        echo "Error: $var must be a number, got '$val' in config.env." >&2
        exit 1
    fi
done

if ! valid_ipv4_address "$BIND_HOST"; then
    echo "Error: BIND_HOST must be an IPv4 address — 0.0.0.0 for every interface, 127.0.0.1 for this machine only, got '${BIND_HOST}' in config.env." >&2
    exit 1
fi

# The published address must belong to this machine now, or the port cannot
# be bound. An interface that comes up later (a VPN, Tailscale) is worth
# starting anyway, so this only warns and names what is here.
if [[ "$BIND_HOST" != "0.0.0.0" && "$BIND_HOST" != "127.0.0.1" ]]; then
    HOST_ADDRESSES="$(hostname -I 2>/dev/null || true)"
    if [[ -n "$HOST_ADDRESSES" ]] && ! tr ' ' '\n' <<<"$HOST_ADDRESSES" | grep -qx "$BIND_HOST"; then
        warn "$BIND_HOST is not an address on this machine, so the port can't be published on it."
        warn "Addresses here: ${HOST_ADDRESSES// /  }"
        warn "Fix BIND_HOST in config.env, or bring that interface up before ./run.sh."
    fi
fi

# Value ranges — same rules setup.sh enforces, for a hand-edited config
if (( 10#$PORT < 1024 || 10#$PORT > 65535 )); then
    echo "Error: PORT must be between 1024 and 65535 (root ports 1-1023 are never used), got '$PORT' in config.env." >&2
    exit 1
fi
if [[ -n "${HALOGEN_KV_SLOTS:-}" ]] && (( 10#$HALOGEN_KV_SLOTS < 1 || 10#$HALOGEN_KV_SLOTS > 64 )); then
    echo "Error: HALOGEN_KV_SLOTS must be between 1 and 64, got '$HALOGEN_KV_SLOTS' in config.env." >&2
    exit 1
fi
if [[ -n "${HALOGEN_KV_SLOTS:-}" ]] && (( 10#$HALOGEN_KV_SLOTS > 8 )); then
    warn "More than 8 slots: past 8 total throughput stops growing — each stream gets slower."
fi
if [[ -n "${HALOGEN_KV_POOL_POSITIONS:-}" ]] && (( 10#$HALOGEN_KV_POOL_POSITIONS < 1 )); then
    echo "Error: HALOGEN_KV_POOL_POSITIONS must be at least 1, got '$HALOGEN_KV_POOL_POSITIONS' in config.env." >&2
    exit 1
fi

# The engine port has no authentication and is never published. The API port
# is fixed at 8731 inside the container and mapped to $PORT on the host;
# HALOGEN_API_KEY, when set, is what protects that port. BIND_HOST picks the
# interface the host port is bound to: 0.0.0.0 is every interface, any other
# address is that one alone.
if [[ "$BIND_HOST" == "0.0.0.0" ]]; then
    PUBLISH=(-p "$PORT:8731")
else
    PUBLISH=(-p "$BIND_HOST:$PORT:8731")
fi

# ── Registry models other than the main one ──────────────────────────────────
# Each starts from its own registry entry: image, context, and folder. The
# config.env tuning (slots, KV, vision, key) belongs to the main model, so
# these start with the engine's own defaults plus what the entry names.
if [[ "$MODEL_KEY" != "${MODEL_KEYS[0]}" ]]; then
    declare -n m_label="MODEL_LABEL_$MODEL_KEY"
    declare -n m_container="MODEL_CONTAINER_$MODEL_KEY"
    declare -n m_image="MODEL_IMAGE_$MODEL_KEY"
    declare -n m_ctx="MODEL_CTX_$MODEL_KEY"
    m_dir="$(model_dir "$MODEL_KEY")"
    m_image="${m_image:-$HALOGEN_IMAGE}"
    if [[ ! -d "$m_dir" ]]; then
        echo "Error: $m_label weights are not in $m_dir. Install them first." >&2
        exit 1
    fi
    # Every model answers on the same port, so whatever runs must leave first.
    for running_key in "${MODEL_KEYS[@]}"; do
        declare -n r_container="MODEL_CONTAINER_$running_key"
        if podman_container_running "$r_container"; then
            echo "Stopping the running model: $m_label needs the same port."
            podman stop -t "$HFS_GRACE" "$r_container"
        fi
        unset -n r_container
    done
    podman rm -f "$m_container" 2>/dev/null || true
    if ! podman image exists "$m_image" 2>/dev/null; then
        info "Image not found. Pulling $m_image ..."
        podman pull "$m_image"
    fi
    echo "Starting $m_label: context $m_ctx, weights $m_dir."
    exec podman run --rm --name "$m_container" \
      "${PUBLISH[@]}" \
      --device /dev/kfd --device /dev/dri --group-add keep-groups \
      --security-opt seccomp=unconfined --ipc=host --ulimit memlock=-1:-1 \
      -e "HALOGEN_CTX=$m_ctx" \
      -v "$m_dir:/models:ro" \
      "$m_image"
fi

CONTAINER_NAME="$MODEL_CONTAINER_qwen"

if [[ ! -d "$MODELS_DIR" ]]; then
    echo "Error: weights directory not found: $MODELS_DIR" >&2
    echo "Re-run ./setup.sh to create it." >&2
    exit 1
fi

# ── Weights pre-flight ───────────────────────────────────────────────────────
# The container's HALOGEN_DOWNLOAD only fires when the checkpoint is ABSENT —
# a truncated or corrupt file on disk is never re-fetched by the engine, and a
# missing vision sidecar is never fetched at all. This check covers both:
# missing files (offer the download the container would have done anyway) and
# present-but-wrong files (which only this check repairs). It never blocks:
# declining leaves the container to do exactly what it did before.
VISION_FLAG=0
if [[ "${HALOGEN_VISION_TOWER:-}" == "1" ]]; then
    VISION_FLAG=1
fi
# Which quant this start runs. Unset HALOGEN_CHECKPOINT means v2, the
# engine's own default; the pre-flight checks and any download follow that
# choice so a v2 start is never measured against w4b's files.
CK_BASE="$(selected_checkpoint)"
DOWNLOAD_GIB="$(quant_download_gib "$CK_BASE")"

# The 8-bit KV cache runs when config.env asks for it, when the model is the
# low VRAM quant (ht43 always pairs with it), or when --lowvram forces it for
# this start. Otherwise the engine's 16-bit cache stays.
KV8_ON=false
if [[ "${HALOGEN_KV8:-}" == "1" || "$CK_BASE" == "$HF_HT43_CHECKPOINT_FILE" ]]; then
    KV8_ON=true
fi
if [[ "$LOWVRAM" == "true" ]]; then
    KV8_ON=true
fi
WEIGHTS_RC=0
WEIGHTS_STATUS="$(weights_check "$MODELS_DIR" "$VISION_FLAG" auto "$CK_BASE" 2>/dev/null)" || WEIGHTS_RC=$?
if (( WEIGHTS_RC != 0 )); then
    warn "Some weights missing in $MODELS_DIR:"
    while read -r st file detail; do
        case "$st" in
            missing)    warn "missing:    $file" ;;
            incomplete) warn "incomplete: $file ($detail)" ;;
        esac
    done <<<"$WEIGHTS_STATUS"
    while read -r st file detail; do
        case "$st" in
            ok|unverified) ok "present:    $file" ;;
        esac
    done <<<"$WEIGHTS_STATUS"
    echo ""
    echo "  A download resumes from what is already on disk. The engine's own"
    echo "  HALOGEN_DOWNLOAD fetches a MISSING checkpoint on start, but it"
    echo "  never repairs a file that is present and the wrong size."
    echo ""
    # Quote what this download actually fetches: files already on disk at the
    # right size (the shared lookup table, the vision sidecar) are not in it.
    DOWNLOAD_GIB="$(weights_remaining_gib "$MODELS_DIR" "$VISION_FLAG" "$CK_BASE")"
    if (( DOWNLOAD_GIB == 0 )); then
        DOWNLOAD_GIB="$(quant_download_gib "$CK_BASE")"
    fi
    if [[ ! -t 0 ]]; then
        # No terminal (a detached or scripted start): never answer the
        # download prompt on the user's behalf — a gigabyte-sized download
        # must stay a deliberate choice. The engine's own HALOGEN_DOWNLOAD
        # still fetches a missing checkpoint on start.
        warn "Not a terminal: skipping the download offer. A missing checkpoint"
        warn "is fetched by the engine on start; a corrupt one needs ./setup.sh."
    elif ask_yes_no "  Download / repair the missing weights now (~${DOWNLOAD_GIB} GiB)?" y; then
        if have podman && ! podman image exists "$HALOGEN_IMAGE" 2>/dev/null; then
            info "Pulling the image first (its own 'hf' does the download)..."
            podman pull "$HALOGEN_IMAGE" || warn "Image pull failed."
        fi
        if hf_download_models "$MODELS_DIR" "$HALOGEN_IMAGE" "$VISION_FLAG" "$CK_BASE"; then
            WEIGHTS_RC=0
            WEIGHTS_STATUS="$(weights_check "$MODELS_DIR" "$VISION_FLAG" auto "$CK_BASE" 2>/dev/null)" || WEIGHTS_RC=$?
            if (( WEIGHTS_RC == 0 )); then
                ok "Weights ready."
            else
                DOWNLOAD_GIB="$(weights_remaining_gib "$MODELS_DIR" "$VISION_FLAG" "$CK_BASE")"
                if (( DOWNLOAD_GIB == 0 )); then
                    DOWNLOAD_GIB="$(quant_download_gib "$CK_BASE")"
                fi
                warn "The download finished but the check still reports a problem."
                warn "The engine may fail; re-run ./run.sh to resume, or ./refresh.sh."
            fi
        else
            warn "The download did not finish — continuing; the engine may fail."
        fi
    else
        warn "Continuing without downloading. The engine fetches a missing"
        warn "checkpoint itself (HALOGEN_DOWNLOAD); a corrupt one will fail."
    fi
    echo ""
fi

# The container name must be free: podman refuses a --rm run whose name is
# already taken, stopped or running.
if podman_container_exists "$CONTAINER_NAME"; then
    echo "Error: a container named '$CONTAINER_NAME' already exists (it may be stopped)." >&2
    echo "Run ./stop.sh first, then ./run.sh again." >&2
    exit 1
fi

# Build the image args
CMD=(podman run --rm --name "$CONTAINER_NAME")
CMD+=(--device /dev/kfd --device /dev/dri)
CMD+=(--group-add keep-groups)
CMD+=(--ipc=host)
CMD+=("${PUBLISH[@]}")
CMD+=(-e "HALOGEN_DOWNLOAD=$DOWNLOAD_REPO")
CMD+=(-v "$MODELS_DIR:/models")

# Engine configuration from config.env (unset keys use the image's defaults)
CMD+=(-e "HALOGEN_KV_SLOTS=${HALOGEN_KV_SLOTS:-4}")
if [[ "$KV8_ON" == "true" ]]; then
    CMD+=(-e "HALOGEN_KV8=1")
fi
if [[ -n "${HALOGEN_KV_POOL_POSITIONS:-}" ]]; then
    CMD+=(-e "HALOGEN_KV_POOL_POSITIONS=$HALOGEN_KV_POOL_POSITIONS")
fi
if [[ -n "${HALOGEN_CTX:-}" ]]; then
    CMD+=(-e "HALOGEN_CTX=$HALOGEN_CTX")
fi
if [[ -n "${HALOGEN_MODEL_ID:-}" ]]; then
    CMD+=(-e "HALOGEN_MODEL_ID=$HALOGEN_MODEL_ID")
fi

# Which checkpoint the engine loads, as a path inside the container's
# /models volume. Unset passes nothing, and the engine picks its own
# default (v2 on a fresh volume, or the w4b it finds on an older one).
if [[ -n "${HALOGEN_CHECKPOINT:-}" ]]; then
    CMD+=(-e "HALOGEN_CHECKPOINT=$HALOGEN_CHECKPOINT")
fi

# API key. Passed only when non-empty: the engine refuses to start on
# HALOGEN_API_KEY set to an empty value, so a key that failed to expand
# cannot leave the port open. Forwarding an empty one from a hand-edited
# config would take the server down, so it is dropped here instead.
if [[ -n "${HALOGEN_API_KEY:-}" ]]; then
    CMD+=(-e "HALOGEN_API_KEY=$HALOGEN_API_KEY")
fi

# Vision: off unless the tower flag is set
if [[ "${HALOGEN_VISION_TOWER:-}" == "1" ]]; then
    CMD+=(-e "HALOGEN_VISION_TOWER=1")
fi

# Reasoning effort for requests that send none (requests that name their
# own effort win). Unset = the engine's default, the chat template's xhigh.
if [[ -n "${HALOGEN_REASONING_EFFORT:-}" ]]; then
    CMD+=(-e "HALOGEN_REASONING_EFFORT=$HALOGEN_REASONING_EFFORT")
fi

# Optional HF token: the engine's own HALOGEN_DOWNLOAD uses it for higher
# rate limits. Read from the environment or config.env; never written by
# setup.
if [[ -n "${HF_TOKEN:-}" ]]; then
    CMD+=(-e "HF_TOKEN=$HF_TOKEN")
fi

# Free-form extras: space-separated KEY=value pairs, one -e each.
# shellcheck disable=SC2086
if [[ -n "${HALOGEN_EXTRA_ENV:-}" ]]; then
    for pair in $HALOGEN_EXTRA_ENV; do
        if [[ "$pair" != *=* ]]; then
            echo "Error: HALOGEN_EXTRA_ENV entry '$pair' is not KEY=value." >&2
            exit 1
        fi
        CMD+=(-e "$pair")
    done
fi

# The two cannot be combined: the server refuses to start and names both.
if [[ "$KV8_ON" == "true" && "${HALOGEN_EXTRA_ENV:-}" == *HALOGEN_COMPOSABLE_CONTEXT=1* ]]; then
    warn "The 8-bit KV cache and HALOGEN_COMPOSABLE_CONTEXT=1 cannot be combined. Halogen Flash will refuse to start."
fi

CMD+=("$HALOGEN_IMAGE")

# Pull the image if it is not here yet
if ! podman image exists "$HALOGEN_IMAGE" 2>/dev/null; then
    info "Image not found. Pulling $HALOGEN_IMAGE ..."
    podman pull "$HALOGEN_IMAGE"
fi

# Host shown in the connection info. A specific address is the address a
# client types, so it stands on its own; 0.0.0.0 is not one, so the
# machine's own first address is shown instead.
DISPLAY_HOST="$BIND_HOST"
if [[ "$BIND_HOST" == "0.0.0.0" ]]; then
    DISPLAY_HOST="$(hostname -I 2>/dev/null | awk '{print $1}')"
    if [[ -z "$DISPLAY_HOST" ]]; then
        DISPLAY_HOST="$BIND_HOST"
    fi
fi

# Print connection info
echo ""
echo "============================================"
echo " ${MODEL_LABEL_qwen} Server ($CONTAINER_NAME)"
echo "============================================"
echo ""
echo "  Image:      $(image_display "$HALOGEN_IMAGE")"
echo "  Weights:    $MODELS_DIR"
echo "  Checkpoint: $CK_BASE"
echo "  Slots:      ${HALOGEN_KV_SLOTS:-4 (default)}"
echo "  Vision:     $([[ "${HALOGEN_VISION_TOWER:-}" == "1" ]] && echo on || echo off)"
if [[ "$KV8_ON" == "true" ]]; then
echo "  KV cache:   8-bit"
else
echo "  KV cache:   16-bit"
fi
echo ""
echo "  Endpoint:  http://$DISPLAY_HOST:$PORT/v1/chat/completions"
echo "  Health:    http://$DISPLAY_HOST:$PORT/health"
if [[ -n "${HALOGEN_API_KEY:-}" ]]; then
echo "  API key:   $HALOGEN_API_KEY"
echo "  Clients send it as   Authorization: Bearer $HALOGEN_API_KEY"
echo "                   or  x-api-key: $HALOGEN_API_KEY"
elif [[ "$BIND_HOST" != "127.0.0.1" ]]; then
echo ""
echo "  NOTE: UNAUTHENTICATED. Anyone who can reach $DISPLAY_HOST can use this server."
echo "  ./refresh.sh offers to add an API key."
fi
echo ""
echo "  Stop:      Ctrl + C"
echo "             OR run ./stop.sh from another terminal"
echo ""
if (( WEIGHTS_RC != 0 )); then
echo "  The weights are not complete: this start downloads them (~${DOWNLOAD_GIB} GiB,"
echo "  resumes if interrupted) and then loads them for minutes."
fi
echo ""
echo "============================================"
echo ""

# Run in foreground. With --log, everything the engine prints is also kept in
# a file — the whole story for anyone debugging a bad start.
if [[ "$LOG" == "true" ]]; then
    mkdir -p "$SCRIPT_DIR/logs"
    LOG_FILE="$SCRIPT_DIR/logs/run-$(date +%Y-%m-%d-%H-%M-%S).log"
    info "Also writing output to: $LOG_FILE"
    status=0
    "${CMD[@]}" 2>&1 | tee "$LOG_FILE" || status=$?
    echo ""
    info "Log saved: $LOG_FILE"
    exit "$status"
fi

exec "${CMD[@]}"
