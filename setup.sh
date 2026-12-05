#!/usr/bin/env bash
# setup.sh — Interactive onboarding for Qwen3.8-Flash-Next via halogen-flash-server
# on AMD Strix Halo.
#
# Usage: ./setup.sh [--lowvram]
#   --lowvram   set up the low VRAM model (ht43) with the 8-bit KV cache
#
# Writes config.env (plain KEY=value data) which run.sh reads. Re-running
# setup.sh backs the old file up to backups/ before overwriting it.
# The engine is halogen-flash-server: a prebuilt container image. No local
# builds. Weights (~110 GiB) are fetched by the container on first start
# (HALOGEN_DOWNLOAD); setup offers the same transfer itself, so a completed
# setup usually means ./run.sh starts a server rather than a download.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="$SCRIPT_DIR/config.env"

# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

require_not_root

# ── Flags ────────────────────────────────────────────────────────────────────
# --lowvram picks the smaller model (ht43) and always pairs it with the
# 8-bit KV cache. Without it, setup runs v2 with the 16-bit cache as before.
LOWVRAM=false
for arg in "$@"; do
    case "$arg" in
        --lowvram) LOWVRAM=true ;;
        *)
            echo "Error: unknown option: $arg (usage: ./setup.sh [--lowvram])" >&2
            exit 1
            ;;
    esac
done

# Ctrl-C: say where things stand and how to finish. The config is written
# only after every question, so the flag distinguishes "interrupted during
# questions" from "interrupted during downloads".
CONFIG_WRITTEN=false
on_interrupt() {
    echo ""
    if [[ "$CONFIG_WRITTEN" == "true" ]]; then
        warn "Setup interrupted (Ctrl-C). Config saved to $CONFIG_FILE. Run ./setup.sh to finish."
    elif [[ "${BOOT_HANDLED:-false}" == "true" ]]; then
        warn "Setup interrupted (Ctrl-C). Boot change applied, config not saved. Run ./setup.sh to finish."
    else
        warn "Setup interrupted (Ctrl-C). Nothing was saved. Run ./setup.sh to finish."
    fi
    if [[ "${MODELS_DIR_PENDING:-false}" == "true" ]]; then
        warn "Create the weights directory first: ${MODELS_DIR:-<unset>}"
    fi
    exit 130
}
trap on_interrupt INT

# The version this repo ships. The single source of truth is in lib/common.sh.
DEFAULT_IMAGE="$HALOGEN_RECOMMENDED_IMAGE"
MODELS_DIR="$HOME/models/halogen-models"
CHECKPOINT_FILE="$HF_CHECKPOINT_FILE"
VISION_FILE="qwen38-flash-next-vision.hgn"
DISK_MIN_GIB=130
HALOGEN_KV8=0
MODEL_FOLDER_LABEL="model"
if [[ "$LOWVRAM" == "true" ]]; then
    # The low VRAM model holds about 8 GiB less in memory than v2, and the
    # 8-bit KV cache nearly halves the attention cache on top of that.
    CHECKPOINT_FILE="$HF_HT43_CHECKPOINT_FILE"
    DISK_MIN_GIB=120
    HALOGEN_KV8=1
    MODEL_FOLDER_LABEL="low VRAM model"
fi
QUANT_DOWNLOAD_GIB="$(quant_download_gib "$CHECKPOINT_FILE")"

# Preserve an existing weights location across setup runs (extracted by grep
# — we deliberately do NOT execute the old config here).
if [[ -f "$CONFIG_FILE" ]]; then
    PRESERVED_MODELS_DIR="$(grep -E '^MODELS_DIR=' "$CONFIG_FILE" 2>/dev/null | tail -n1 | cut -d= -f2- || true)"
    if [[ -n "$PRESERVED_MODELS_DIR" && "$PRESERVED_MODELS_DIR" = /* ]]; then
        MODELS_DIR="$PRESERVED_MODELS_DIR"
    fi
fi

# Preserve an existing API key across setup runs. setup.sh overwrites
# config.env with no backup, so without this every re-run would mint a new
# key and break every client and agent already configured with the old one.
PRESERVED_API_KEY=""
if [[ -f "$CONFIG_FILE" ]]; then
    PRESERVED_API_KEY="$(grep -E '^HALOGEN_API_KEY=' "$CONFIG_FILE" 2>/dev/null | tail -n1 | cut -d= -f2- || true)"
fi
API_KEY="$PRESERVED_API_KEY"

# ── Detect OS ────────────────────────────────────────────────────────────────
OS_ID="unknown"
OS_VERSION=""
if [[ -r /etc/os-release ]]; then
    # shellcheck source=/dev/null
    . /etc/os-release
    OS_ID="${ID:-unknown}"
    OS_VERSION="${VERSION_ID:-}"
fi
case "$OS_ID" in
    fedora)        OS_LABEL="Fedora ${OS_VERSION:-}" ;;
    ubuntu|debian) OS_LABEL="${OS_ID^} ${OS_VERSION:-}" ;;
    arch)          OS_LABEL="Arch Linux" ;;
    *)             OS_LABEL="${PRETTY_NAME:-$OS_ID}" ;;
esac

# ── Package installs ─────────────────────────────────────────────────────────
# The packages this setup needs carry the same name on all three distros, with
# one exception: Arch names its Python package 'python' (it provides the
# python3 command), where Fedora and Debian/Ubuntu name it 'python3'.
pkg_for_distro() {
    if [[ "$1" == "python3" && "$OS_ID" == "arch" ]]; then
        printf 'python'
    else
        printf '%s' "$1"
    fi
}

pkg_install() {
    case "$OS_ID" in
        fedora)
            sudo dnf install -y "$@" ;;
        ubuntu|debian)
            sudo apt update && sudo apt install -y "$@" ;;
        arch)
            sudo pacman -S --needed "$@" ;;
        *)
            return 1 ;;
    esac
}

# The same command as the user would type it, shown before asking.
pkg_install_display() {
    case "$OS_ID" in
        fedora)
            printf 'sudo dnf install -y %s' "$*" ;;
        ubuntu|debian)
            printf 'sudo apt update && sudo apt install -y %s' "$*" ;;
        arch)
            printf 'sudo pacman -S --needed %s' "$*" ;;
        *)
            printf '(no automatic install for %s)' "$OS_ID" ;;
    esac
}

# sudo is a prerequisite, never something this script configures. Who holds
# privilege, and under what policy, belongs to the owner of the machine.
require_sudo() {
    have sudo && return 0
    echo ""
    warn "sudo is not installed. Setup needs it to add packages."
    echo ""
    echo "  On Arch, run as root:"
    echo ""
    echo "      pacman -S --needed sudo"
    echo "      usermod -aG wheel $TARGET_USER"
    echo "      visudo -f /etc/sudoers.d/wheel    # add: %wheel ALL=(ALL:ALL) ALL"
    echo ""
    echo "  Then log out, log back in, and run ./setup.sh again."
    exit 1
}

# Everything setup.sh installs, checked the same way on every distro.
# Format: "<command>:<package>:<what it is for>". The command is what gets
# tested — tuned installs tuned-adm, and tuned-adm is what setup calls.
# pkg_for_distro() translates the package name when the distros differ.
REQUIRED_TOOLS=(
    "git:git:cloning this repo and running ./refresh.sh after a git pull"
    "curl:curl:reading the model repo's sha256 list, and the fallback downloader"
    "python3:python3:reading the model repo's sha256 and size list"
    "podman:podman:running the engine container"
    "tuned-adm:tuned:applying the accelerator-performance profile"
)

echo ""
info "=== Required tools (detected: $OS_LABEL) ==="

TARGET_USER="$(id -un)"
require_sudo

# Set by the GPU group step and the kernel step; read by the reboot gate below.
NEEDS_RELOGIN=false
NEEDS_REBOOT_NOW=false

# join_names <name>... — "a, b, c" for display.
join_names() {
    local out="" name
    for name in "$@"; do
        out="${out:+$out, }$name"
    done
    printf '%s' "$out"
}

missing_pkgs=()
missing_names=()
for entry in "${REQUIRED_TOOLS[@]}"; do
    cmd="${entry%%:*}"
    rest="${entry#*:}"
    pkg="${rest%%:*}"
    if have "$cmd"; then
        ok "$pkg present"
    else
        missing_names+=("$pkg")
        missing_pkgs+=("$(pkg_for_distro "$pkg")")
    fi
done

if ((${#missing_pkgs[@]} > 0)); then
    warn "Not installed: $(join_names "${missing_names[@]}")"
    echo ""
    echo "  Will run: $(pkg_install_display "${missing_pkgs[@]}")"
    if ask_yes_no "  Install these now?" y; then
        pkg_install "${missing_pkgs[@]}" || warn "The package manager reported a failure."
        hash -r 2>/dev/null || true
    fi
fi

# Required means required: re-check rather than trust the install exit code.
still_missing=()
for entry in "${REQUIRED_TOOLS[@]}"; do
    cmd="${entry%%:*}"
    rest="${entry#*:}"
    pkg="${rest%%:*}"
    if ! have "$cmd"; then
        still_missing+=("$pkg")
    fi
done
if ((${#still_missing[@]} > 0)); then
    still_list="$(join_names "${still_missing[@]}")"
    case "$OS_ID" in
        fedora|ubuntu|debian|arch)
            still_pkgs=()
            for pkg in "${still_missing[@]}"; do
                still_pkgs+=("$(pkg_for_distro "$pkg")")
            done
            err "Still missing: $still_list. Run ./setup.sh again to retry the install
        OR install them yourself: $(pkg_install_display "${still_pkgs[@]}")"
            ;;
        *)
            err "Still missing: $still_list. Run ./setup.sh again to retry the install
        OR install them with your package manager."
            ;;
    esac
fi
ok "All required tools are in place."

# ── Detect hardware / kernel ─────────────────────────────────────────────────
echo ""
echo "============================================"
echo " Qwen3.8-Flash-Next (Halogen Flash server)"
echo " Interactive Setup"
echo "============================================"
echo ""

MEM_TOTAL_GIB=$(awk '/MemTotal/ {printf "%.0f", $2/1048576}' /proc/meminfo)
MEM_AVAIL_GIB=$(awk '/MemAvailable/ {printf "%.0f", $2/1048576}' /proc/meminfo)
info "Total RAM: ${MEM_TOTAL_GIB} GiB  Available: ${MEM_AVAIL_GIB} GiB"
if [[ "$LOWVRAM" == "true" ]]; then
    info "Using the low VRAM model (ht43) and the 8-bit KV cache."
fi

# ── GPU device access ────────────────────────────────────────────────────────
# The engine opens /dev/kfd and a /dev/dri/render* node. On Fedora and Arch the
# udev default makes those nodes world-readable/writable; on Ubuntu they are
# 0660 root:render, so group membership is the gate. Test actual access rather
# than group membership — it is correct on every distro. AMD's documented fix
# (add both groups) is the remedy, not the test.
info "=== GPU access ==="
RENDER_NODE="$(compgen -G '/dev/dri/renderD*' 2>/dev/null | head -n1 || true)"
GPU_ACCESS_REASON=""
if [[ ! -e /dev/kfd ]]; then
    GPU_ACCESS_REASON="/dev/kfd is missing — the amdgpu/KFD driver isn't loaded."
elif [[ ! -r /dev/kfd || ! -w /dev/kfd ]]; then
    GPU_ACCESS_REASON="/dev/kfd is not readable/writable by your user."
elif [[ -z "$RENDER_NODE" || ! -r "$RENDER_NODE" ]]; then
    GPU_ACCESS_REASON="the GPU render node (/dev/dri/renderD*) is missing or not readable."
fi

if [[ -z "$GPU_ACCESS_REASON" ]]; then
    ok "Your user can access the GPU devices."
else
    warn "GPU access check failed: $GPU_ACCESS_REASON"
    echo "  Usually fixed by adding you to the render and video groups:"
    echo ""
    echo "    sudo usermod -aG render,video $TARGET_USER"
    echo ""
    if have sudo && ask_yes_no "  Run that now?" y; then
        if sudo usermod -aG render,video "$TARGET_USER"; then
            ok "Groups updated. Takes effect in a new session."
            NEEDS_RELOGIN=true
        else
            err "Couldn't update the groups. Run the command above yourself, then run ./setup.sh again."
        fi
    else
        err "GPU access is required. Add the groups, then run ./setup.sh again."
    fi
fi
echo ""

CMDLINE=$(cat /proc/cmdline 2>/dev/null || echo "")
cmdline_has() {
    # Substring match, no pipe — no pipefail/SIGPIPE edge cases.
    [[ "$CMDLINE" == *" $1 "* || "$CMDLINE" == "$1 *" || "$CMDLINE" == *" $1" || "$CMDLINE" == "$1" ]]
}

# The kernel command line this repo recommends (validated on a 128 GiB
# Strix Halo). ttm.pages_limit and amdgpu.gttsize are a matched pair —
# pages_limit x 4 KiB = gtts size (120 GiB).
EXPECTED_PARAMS=(
    "amd_iommu=off"
    "ttm.pages_limit=31457280"
    "amdgpu.gttsize=122880"
)
MISSING_PARAMS=()
for p in "${EXPECTED_PARAMS[@]}"; do
    if ! cmdline_has "$p"; then
        MISSING_PARAMS+=("$p")
    fi
done

# The command block that adds the params, without the reboot: setup runs this
# block when it applies them, and the manual path prints it followed by the
# reboot. Built here so it sits beside the check that found the problem.
NEEDS_REBOOT=false
BOOT_HANDLED=false
BOOT_FAMILY="unknown"
BOOT_INSTRUCTIONS=""
if ((${#MISSING_PARAMS[@]} > 0)); then
    NEEDS_REBOOT=true
    KERNEL_ARGS="${MISSING_PARAMS[*]}"
    # Prefer grubby (Fedora/RHEL family): the recommended tool, works with BLS
    # entries where grub2-mkconfig alone does not propagate kernel args.
    if have grubby; then
        BOOT_FAMILY="grubby"
        BOOT_INSTRUCTIONS="  # Fedora: updates every boot entry
  sudo grubby --update-kernel=ALL --args='$KERNEL_ARGS'"
    elif [[ -d /boot/loader/entries || -f /etc/kernel/cmdline ]]; then
        BOOT_FAMILY="systemd-boot"
        BOOT_INSTRUCTIONS="  # systemd-boot: add to /etc/kernel/cmdline:
  #   $KERNEL_ARGS
  #
  # Then rebuild:
  sudo kernel-install add \"\$(uname -r)\" \"/boot/vmlinuz-\$(uname -r)\" \"/boot/initramfs-\$(uname -r).img\""
    elif [[ -f /etc/default/grub ]]; then
        BOOT_FAMILY="grub"
        # The rebuild command and the grub.cfg path differ by family.
        # Debian/Ubuntu: update-grub (from grub2-common), config at
        # /boot/grub/grub.cfg. RPM distros: grub2-mkconfig, config at
        # /boot/grub2/grub.cfg. grubby normally catches the RPM family
        # above; this is the path when it is not installed.
        case "$OS_ID" in
            ubuntu|debian|arch)
                # Arch and Debian/Ubuntu share the grub-mkconfig name and the
                # /boot/grub/grub.cfg location.
                if have update-grub; then
                    GRUB_REBUILD="sudo update-grub"
                else
                    GRUB_REBUILD="sudo grub-mkconfig -o /boot/grub/grub.cfg"
                fi
                ;;
            fedora|rhel|centos|rocky|almalinux)
                GRUB_REBUILD="sudo grub2-mkconfig -o /boot/grub2/grub.cfg"
                ;;
            *)
                if have update-grub; then
                    GRUB_REBUILD="sudo update-grub"
                elif have grub2-mkconfig; then
                    GRUB_REBUILD="sudo grub2-mkconfig -o /boot/grub2/grub.cfg"
                else
                    GRUB_REBUILD="sudo grub-mkconfig -o /boot/grub/grub.cfg"
                fi
                ;;
        esac
        BOOT_INSTRUCTIONS="  # GRUB: appends the settings and rebuilds grub.cfg:
  sudo sed -i 's/^GRUB_CMDLINE_LINUX_DEFAULT=\"\(.*\)\"$/GRUB_CMDLINE_LINUX_DEFAULT=\"\1 $KERNEL_ARGS\"/' /etc/default/grub && $GRUB_REBUILD"
    else
        BOOT_INSTRUCTIONS="  # Add these kernel boot params (method depends on your distro):
  #   $KERNEL_ARGS"
    fi
fi

# True when every missing param is already written to the bootloader config.
# They can be waiting for a reboot rather than missing, and appending them a
# second time would duplicate them in the boot entry.
boot_params_in_config() {
    local p text=""
    case "$BOOT_FAMILY" in
        grubby)       text="$(sudo grubby --info=ALL 2>/dev/null)" ;;
        systemd-boot) text="$(cat /etc/kernel/cmdline 2>/dev/null)" ;;
        grub)         text="$(grep -E '^GRUB_CMDLINE_LINUX' /etc/default/grub 2>/dev/null)" ;;
        *)            return 1 ;;
    esac
    for p in "${MISSING_PARAMS[@]}"; do
        [[ "$text" == *"$p"* ]] || return 1
    done
    return 0
}

# Add the missing params with the tool that owns this bootloader, then confirm
# they landed. Every path backs up the file it edits first, and a failed
# confirmation returns non-zero so the caller falls back to the printed
# commands and the backup stays on disk.
apply_boot_params() {
    local p rc=0 stamp current
    stamp="$(date +%Y%m%d-%H%M%S)"

    case "$BOOT_FAMILY" in
        grubby)
            sudo grubby --update-kernel=ALL --args="${MISSING_PARAMS[*]}" || return 1
            for p in "${MISSING_PARAMS[@]}"; do
                sudo grubby --info=ALL 2>/dev/null | grep -Fq -- "$p" || rc=1
            done
            ;;
        systemd-boot)
            sudo cp -a /etc/kernel/cmdline "/etc/kernel/cmdline.$stamp.bak" || return 1
            current="$(cat /etc/kernel/cmdline 2>/dev/null)" || return 1
            printf '%s %s\n' "$current" "${MISSING_PARAMS[*]}" | sudo tee /etc/kernel/cmdline >/dev/null || return 1
            sudo kernel-install add "$(uname -r)" "/boot/vmlinuz-$(uname -r)" "/boot/initramfs-$(uname -r).img" || return 1
            for p in "${MISSING_PARAMS[@]}"; do
                grep -Fq -- "$p" /etc/kernel/cmdline 2>/dev/null || rc=1
            done
            ;;
        grub)
            sudo cp -a /etc/default/grub "/etc/default/grub.$stamp.bak" || return 1
            sudo sed -i "s/^GRUB_CMDLINE_LINUX_DEFAULT=\"\(.*\)\"\$/GRUB_CMDLINE_LINUX_DEFAULT=\"\1 ${MISSING_PARAMS[*]}\"/" /etc/default/grub || return 1
            # shellcheck disable=SC2086  # a fixed two-word command from the case above
            $GRUB_REBUILD || return 1
            for p in "${MISSING_PARAMS[@]}"; do
                grep -Fq -- "$p" /etc/default/grub || rc=1
            done
            ;;
        *)
            return 1
            ;;
    esac
    return $rc
}

# The caution belongs with the commands wherever they are shown.
print_boot_caution() {
    warn "This edits your boot loader. A mistake can stop the machine from booting. Consult your distro's documentation if you are unsure."
    echo ""
}

# What setup offers to run.
print_boot_offer() {
    print_boot_caution
    echo "  setup.sh will run:"
    echo ""
    echo "$BOOT_INSTRUCTIONS"
    echo ""
    echo "  Applies after your next reboot."
    echo ""
}

# What a user runs by hand.
print_boot_manual() {
    print_boot_caution
    echo "  Add them yourself, then reboot:"
    echo ""
    echo "$BOOT_INSTRUCTIONS"
    echo "  sudo reboot"
}

info "GPU settings: $(( ${#EXPECTED_PARAMS[@]} - ${#MISSING_PARAMS[@]} )) of ${#EXPECTED_PARAMS[@]} active"
if ((${#MISSING_PARAMS[@]} > 0)); then
    warn "Missing from your boot command line: ${MISSING_PARAMS[*]}"
    echo ""
    if boot_params_in_config; then
        info "Already in the boot settings. They apply after the next reboot."
        BOOT_HANDLED=true
    elif [[ "$BOOT_FAMILY" == "unknown" ]]; then
        print_boot_manual
    else
        print_boot_offer
        if ask_yes_no "  Apply them now?" y; then
            if apply_boot_params; then
                ok "Kernel params added. They take effect after a reboot."
                BOOT_HANDLED=true
            else
                warn "Applying them failed — run the command above by hand, then reboot."
            fi
        else
            echo "  Skipped. Run the command above by hand, then reboot:"
            echo "  sudo reboot"
        fi
    fi
fi
echo ""
# ── Kernel version ───────────────────────────────────────────────────────────
# Checked after the GPU groups so that one reboot can fix both. Ubuntu gets an
# offer to install the HWE kernel; other distros are told, not installed for.
KERNEL_RELEASE="$(uname -r)"
KERNEL_MAJOR="${KERNEL_RELEASE%%.*}"
KERNEL_TOO_OLD=false
if ! [[ "$KERNEL_MAJOR" =~ ^[0-9]+$ ]] || (( KERNEL_MAJOR < 7 )); then
    KERNEL_TOO_OLD=true
fi

if [[ "$KERNEL_TOO_OLD" == "true" && "$OS_ID" == "ubuntu" ]]; then
    echo ""
    warn "Kernel $KERNEL_RELEASE is too old. The engine needs 7.0 or newer."
    echo ""
    echo "  Ubuntu ships 7.0 in the HWE kernel."
    echo "  Will run: sudo apt update && sudo apt install -y linux-generic-hwe-24.04"
    echo ""
    if ask_yes_no "  Install it now?" y; then
        if sudo apt update && sudo apt install -y linux-generic-hwe-24.04; then
            ok "HWE kernel installed."
            NEEDS_REBOOT_NOW=true
        else
            err "Kernel install failed. Install 7.0 or newer yourself, then run ./setup.sh again."
        fi
    else
        err "Kernel $KERNEL_RELEASE is too old. Install kernel 7.0+ (sudo apt install -y linux-generic-hwe-24.04),
reboot, then run ./setup.sh again."
    fi
elif [[ "$KERNEL_TOO_OLD" == "true" ]]; then
    err "Kernel $KERNEL_RELEASE is too old. Boot kernel 7.0 or newer, then run ./setup.sh again."
else
    ok "Kernel $KERNEL_RELEASE (7.0+ required)."
fi

# ── One reboot covers everything that needs one ──────────────────────────────
# A new kernel and new group membership both land at the same boot, and nothing
# is configured until both are in effect.
if [[ "${NEEDS_REBOOT_NOW}" == "true" || "${NEEDS_RELOGIN}" == "true" ]]; then
    echo ""
    echo "============================================"
    warn "REBOOT REQUIRED"
    echo "============================================"
    echo ""
    if [[ "${NEEDS_REBOOT_NOW}" == "true" && "${NEEDS_RELOGIN}" == "true" ]]; then
        echo "  Reboot into the new kernel to apply the render and video group changes."
    elif [[ "${NEEDS_REBOOT_NOW}" == "true" ]]; then
        echo "  Reboot into the new kernel."
    else
        echo "  Reboot to apply the render and video group changes."
    fi
    if ((${#MISSING_PARAMS[@]} > 0)); then
        echo ""
        if [[ "$BOOT_HANDLED" == "true" ]]; then
            echo "  Reboot to apply the boot settings."
        else
            echo "  Boot settings still missing: ${MISSING_PARAMS[*]}"
            echo ""
            print_boot_manual
        fi
    fi
    echo ""
    echo "  Reboot, then run ./setup.sh once again."
    echo ""
    exit 0
fi
echo ""

# ── Step 1: Network binding ──────────────────────────────────────────────────
info "=== Step 1: Network binding ==="
echo "  1) localhost — only accessible on this machine"
echo "  2) 0.0.0.0  — accessible over the network"
echo ""
echo "  Option 2 lets others on your network connect. You'll set an API key next."
echo ""
read -rp "Choice [1]: " net_choice || net_choice=""
net_choice="${net_choice:-1}"

if [[ "$net_choice" == "2" ]]; then
    BIND_HOST="0.0.0.0"
    warn "Network access enabled."
else
    BIND_HOST="127.0.0.1"
    ok "Localhost only. Other machines need an SSH tunnel."
fi

while true; do
    ask_number PORT "Port" "8731"
    if (( 10#$PORT >= 1024 && 10#$PORT <= 65535 )); then
        break
    fi
    echo "  Use a port from 1024 to 65535." >&2
done
echo ""

# ── Step 2: API key ──────────────────────────────────────────────────────────
# Offered on both bindings. The engine requires the key on every route but
# /health, and clients send it the way they already send one — as
# Authorization: Bearer <key> for OpenAI-shaped clients, or x-api-key: <key>
# for Anthropic-shaped ones.
info "=== Step 2: Set API key ==="
if [[ -n "$PRESERVED_API_KEY" ]]; then
    echo "  You already have an API key: ${PRESERVED_API_KEY:0:11}..."
    echo "  Keep it so your apps keep working."
    if ask_yes_no "  Keep the existing API key? (RECOMMENDED)" y; then
        API_KEY="$PRESERVED_API_KEY"
        ok "Keeping your existing API key."
    else
        API_KEY="$(generate_api_key)"
        warn "New key created. Apps/agents still using the old key need to be reconfigured."
    fi
else
    echo "  Currently no API key is set. Any program can access Halogen Server without a key or password"
    if ask_yes_no "  Generate an API key? (RECOMMENDED)" y; then
        API_KEY="$(generate_api_key)"
        ok "API key generated."
    else
        API_KEY=""
        warn "No API key. Anyone who can reach the port can use this server."
    fi
fi
echo ""

# Switch to the tuned profile. The package itself is already installed (checked
# up front); this only selects the profile, which takes effect immediately.
CURRENT_PROFILE=$(tuned-adm active 2>/dev/null | grep -oP 'Current active profile: \K.*' || echo "unknown")
if [[ "$CURRENT_PROFILE" != "accelerator-performance" ]]; then
    if ask_yes_no 'Set tuned profile to "accelerator-performance"? (Boosts performance)' y; then
        if sudo tuned-adm profile accelerator-performance 2>/dev/null; then
            ok "tuned profile set (no reboot needed)."
        else
            warn "Failed to set tuned profile. Check 'systemctl status tuned'."
        fi
    fi
else
    ok "tuned profile already accelerator-performance."
fi
echo ""

# ── Step 3: Vision (multimodal) ──────────────────────────────────────────────
info "=== Step 3: Vision (multimodal) ==="
echo "  Lets the model understand images. Adds a 0.84 GiB download."
echo ""
echo "  1) Enable vision"
echo "  2) Disable vision — text only"
read -rp "Choice [1]: " vision_choice || vision_choice=""
vision_choice="${vision_choice:-1}"
if [[ "$vision_choice" == "1" ]]; then
    HALOGEN_VISION_TOWER="1"
    ok "Vision enabled."
else
    HALOGEN_VISION_TOWER=""
    ok "Vision disabled. Text only."
fi
echo ""

# ── Step 4: Concurrency ──────────────────────────────────────────────────────
info "=== Step 4: Concurrency ==="
echo "  Maximum simultaneous conversations. 4-8 recommended"
echo ""
while true; do
    ask_number HALOGEN_KV_SLOTS "Slots" "4"
    if (( 10#$HALOGEN_KV_SLOTS >= 1 && 10#$HALOGEN_KV_SLOTS <= 64 )); then
        if (( 10#$HALOGEN_KV_SLOTS <= 8 )); then
            break
        fi
        echo ""
        warn "More than 8 slots is NOT recommended. Above 8, each chat slows down and total speed stops growing."
        if ask_yes_no "  Proceed anyway (NOT recommended)?" n; then
            break
        fi
        echo "  Choose a value between 1 and 8." >&2
    else
        echo "  Please choose a number between 1 and 64 (1-8 recommended)." >&2
    fi
done
echo ""

# ── Step 5: Weights location ─────────────────────────────────────────────────
info "=== Step 5: Weights ==="
# The fallback default used when the user asks to choose a different
# directory after the current one turned out not to exist.
DEFAULT_MODELS_DIR="$HOME/models/halogen-models"
FALLBACK_DEFAULT=false
DIR_ATTEMPTS=0
while true; do
    if [[ "$FALLBACK_DEFAULT" == "true" ]]; then
        THIS_DEFAULT="$DEFAULT_MODELS_DIR"
    else
        THIS_DEFAULT="$MODELS_DIR"
    fi
    echo "  Folder for the ${MODEL_FOLDER_LABEL} (about ${QUANT_DOWNLOAD_GIB} GiB). Press Enter for the default: $THIS_DEFAULT"
    echo "  It must be an absolute path"
    ask MODELS_DIR "Weights directory" "$THIS_DEFAULT"
    FALLBACK_DEFAULT=false
    # Expand a leading ~ the shell does not expand on read input.
    if [[ "${MODELS_DIR:0:1}" == "~" ]]; then
        MODELS_DIR="${MODELS_DIR/#\~/$HOME}"
    fi
    if [[ ! "$MODELS_DIR" = /* ]]; then
        # Bounded retries: an exhausted stdin (Ctrl-D) would otherwise feed
        # the same invalid default forever.
        DIR_ATTEMPTS=$((DIR_ATTEMPTS + 1))
        if (( DIR_ATTEMPTS >= 5 )); then
            err "Too many invalid directory choices. Re-run ./setup.sh."
        fi
        echo "  The weights directory must be an absolute path, got '$MODELS_DIR'." >&2
        continue
    fi
    DIR_ATTEMPTS=0
    if [[ -d "$MODELS_DIR" ]]; then
        break
    fi
    MODELS_DIR_PENDING=true
    echo ""
    echo "  $MODELS_DIR does not exist."
    echo ""
    echo "  1) Create it"
    echo "  2) Choose another folder"
    echo "  3) Exit setup"
    dir_ok=false
    while true; do
        read -rp "Choice [1]: " dir_choice || dir_choice=""
        dir_choice="${dir_choice:-1}"
        case "$dir_choice" in
            1)
                if mkdir -p "$MODELS_DIR"; then
                    ok "Created $MODELS_DIR"
                    MODELS_DIR_PENDING=false
                    dir_ok=true
                else
                    warn "Couldn't create $MODELS_DIR."
                    err "Exiting setup. Create it yourself, then run ./setup.sh again."
                fi
                break
                ;;
            2)
                FALLBACK_DEFAULT=true
                break
                ;;
            3)
                warn "The weights directory ($MODELS_DIR) must exist for the"
                warn "server to run. Create it and re-run ./setup.sh."
                exit 130
                ;;
            *)
                echo "  Please choose 1, 2 or 3." >&2
                ;;
        esac
    done
    if [[ "$dir_ok" == "true" ]]; then
        break
    fi
done

# Query the repo's CURRENT sha256 for the checkpoint FIRST — it decides
# whether an existing checkpoint is usable as-is (no download, so no
# disk-space requirement). Written into config.env so refresh.sh can tell
# "damaged file" from "upstream shipped a new version". Best effort: an
# offline setup leaves it unset (commented) and everything still works.
info "Checking for the latest model version..."
REMOTE_CK_SHA=""
if REMOTE_CK_SHA="$(hf_remote_sha256 "$CHECKPOINT_FILE")"; then
    ok "Latest model version found."
else
    # Exit 2 means curl or python3 is missing, not that the repo is offline.
    case "$?" in
        2) warn "Needs python3 to check the model version. Install it, then run ./setup.sh again." ;;
        *) warn "Couldn't check the model version (offline?)." ;;
    esac
    REMOTE_CK_SHA=""
fi
if [[ "$HALOGEN_VISION_TOWER" == "1" ]]; then
    REMOTE_VISION_SHA=""
    if REMOTE_VISION_SHA="$(hf_remote_sha256 "$VISION_FILE")"; then
        ok "Vision file version found."
    else
        warn "Couldn't check the vision file version. It will be checked after download."
        REMOTE_VISION_SHA=""
    fi
fi
echo ""

# ── Existing checkpoint check ────────────────────────────────────────────────
# A complete checkpoint means ./run.sh downloads nothing, so the ~130 GiB
# free-disk requirement does not apply. Completeness is judged by size: the
# downloader verifies what it fetches, and ./refresh.sh --verify hashes an
# existing file on request.
CK_PATH="$MODELS_DIR/$CHECKPOINT_FILE"
CK_NEEDS_DOWNLOAD=true
size_gib() {
    stat -c '%s' "$1" 2>/dev/null | awk '{printf "%.0f", $1 / 1073741824}'
}

if [[ -f "$CK_PATH" ]]; then
    CK_GIB="$(size_gib "$CK_PATH")"
    CK_MIN_GIB="$(quant_floor_gib "$CHECKPOINT_FILE")"
    if (( CK_GIB >= CK_MIN_GIB )); then
        info "Model found (~${CK_GIB} GiB). It looks complete."
        CK_NEEDS_DOWNLOAD=false
    else
        warn "Model is incomplete (${CK_GIB} GiB of ${CK_MIN_GIB}). ./setup.sh will offer to finish it."
    fi
else
    info "Model not downloaded yet."
fi
echo ""

# ── Legacy w4b volume ────────────────────────────────────────────────────────
# A volume that predates the v2 checkpoint holds w4b, deprecated upstream at
# engine 0.16.2 and outside their release testing since 0.16.1. When v2 is
# not yet on the volume, deleting w4b is what frees the space the download
# needs, so the offer comes before the disk-space gate rather than after a
# failure. When v2 is already installed the two coexist happily: the delete
# is a space reclaim, never a prerequisite, and setup leaves it alone.
LEGACY_CK_PATH="$MODELS_DIR/$HF_LEGACY_CHECKPOINT_FILE"
if [[ -f "$LEGACY_CK_PATH" ]]; then
    LEGACY_TOTAL="$(du -csh "$MODELS_DIR/$HF_LEGACY_CHECKPOINT_FILE" \
        "$MODELS_DIR/$HF_LEGACY_OVERLAY_FILE" "$MODELS_DIR/$HF_SPEED_OVERLAY_FILE" 2>/dev/null \
        | awk 'END { print $1 }')"
    if v2_installed "$MODELS_DIR"; then
        BOTH_QUANTS=1
        warn "Both model versions are on disk. The server uses v2."
        echo "  The old model (w4b) is unused. Deleting it frees space."
        echo ""
        LEGACY_PROMPT="  Delete the w4b files to reclaim ~${LEGACY_TOTAL:-that space}?"
    else
        BOTH_QUANTS=0
        warn "The old model (w4b) is on disk: $LEGACY_CK_PATH"
        echo "  v2 is the current model. Deleting w4b frees ~${LEGACY_TOTAL:-space} for the v2 download."
        echo "  The vision file and tokenizer stay."
        echo ""
        LEGACY_PROMPT="  Delete the w4b files now?"
    fi
    if ask_yes_no "$LEGACY_PROMPT" n; then
        for legacy_f in "$HF_LEGACY_CHECKPOINT_FILE" "$HF_LEGACY_OVERLAY_FILE" "$HF_SPEED_OVERLAY_FILE"; do
            if [[ -f "$MODELS_DIR/$legacy_f" ]]; then
                info "Deleting $legacy_f ($(du -sh "$MODELS_DIR/$legacy_f" | cut -f1))"
                rm -f "$MODELS_DIR/$legacy_f"
            fi
        done
        ok "Old model (w4b) deleted."
    elif (( BOTH_QUANTS == 1 )); then
        ok "Keeping the old model (w4b). The server uses v2."
    else
        warn "Keeping w4b. v2 needs space for both. ./refresh.sh can switch later."
    fi
    echo ""
fi
echo ""

# ── Disk-space gate (only when a download is actually needed) ────────────────
if [[ "$CK_NEEDS_DOWNLOAD" == "true" ]]; then
    avail="$(disk_avail_gib "$MODELS_DIR" 2>/dev/null)" || avail=""
    if [[ -z "$avail" ]]; then
        warn "Could not check free disk space for $MODELS_DIR."
    elif (( avail < DISK_MIN_GIB )); then
        err "Only ${avail} GiB free. Setup needs ${DISK_MIN_GIB} GiB. Free some space, then run ./setup.sh again."
    fi
else
    ok "Model already in place. No download needed."
fi

# ── Write config ─────────────────────────────────────────────────────────────
info "=== Writing config ==="

# Back up the current settings before they are overwritten. The backup keeps
# the API key, so the folder is private, like the one lib/common.sh uses.
if [[ -f "$CONFIG_FILE" ]]; then
    CONFIG_BACKUP_DIR="$SCRIPT_DIR/backups"
    mkdir -p "$CONFIG_BACKUP_DIR"
    chmod 700 "$CONFIG_BACKUP_DIR" 2>/dev/null || true
    CONFIG_BACKUP="$CONFIG_BACKUP_DIR/config.env-$(date +%Y-%m-%d-%H-%M-%S)"
    cp -a "$CONFIG_FILE" "$CONFIG_BACKUP"
    ok "Previous settings saved to: $CONFIG_BACKUP"
fi

# The key line is written only when a key exists. The engine refuses to
# start on HALOGEN_API_KEY set to an empty value, so a declined key is
# written as a commented placeholder rather than an empty assignment.
API_KEY_LINE="# HALOGEN_API_KEY=          # (no key set; uncomment to require one)"
if [[ -n "$API_KEY" ]]; then
    API_KEY_LINE="HALOGEN_API_KEY=$API_KEY"
fi

# The 8-bit KV cache is written only when --lowvram asked for it. Otherwise
# the line stays commented so the knob is still discoverable; ./run.sh
# --lowvram forces it on for one start without a config change.
KV8_LINE="# HALOGEN_KV8=1                  # 8-bit KV cache (halves KV memory); ./run.sh --lowvram forces it on"
if [[ "$HALOGEN_KV8" == "1" ]]; then
    KV8_LINE=$'# 8-bit KV cache (halves the attention cache memory). Set 0 for 16-bit.\nHALOGEN_KV8=1'
fi

# config.env is the one file here that can hold a secret (HF_TOKEN), so create
# it owner-only. The appends below keep the mode.
(
umask 077
cat > "$CONFIG_FILE" <<CONFIG_EOF
# config.env — Generated by setup.sh on $(date -Iseconds)
# Edit values here. Running setup.sh overwrites this file.

# Server
BIND_HOST=$BIND_HOST
PORT=$PORT

# Weights
MODELS_DIR=$MODELS_DIR

# Engine
HALOGEN_IMAGE=$DEFAULT_IMAGE
HALOGEN_CHECKPOINT=/models/$CHECKPOINT_FILE
$API_KEY_LINE
HALOGEN_KV_SLOTS=$HALOGEN_KV_SLOTS
$KV8_LINE
# Reasoning effort (default: xhigh). Uncomment to change:
# HALOGEN_REASONING_EFFORT=medium
CONFIG_EOF
)

if [[ "$HALOGEN_VISION_TOWER" == "1" ]]; then
    echo "HALOGEN_VISION_TOWER=1" >> "$CONFIG_FILE"
fi

# A plugin cache copy is throwaway: mirror the settings to the machine
# folder so a plugin update cannot lose them.
if [[ "$SCRIPT_DIR" == "$HOME/.claude/plugins/cache/"* ]]; then
    mkdir -p "$HOME/.config/halogen-flash"
    cp -f "$CONFIG_FILE" "$HOME/.config/halogen-flash/config.env"
    chmod 600 "$HOME/.config/halogen-flash/config.env"
fi

# Integrity: the sha256 the HF repo currently lists. refresh.sh compares it
# against the repo again later — a difference means the checkpoint changed
# upstream (or your file is damaged). Unset when the API was unreachable.
if [[ -n "$REMOTE_CK_SHA" ]]; then
    echo "CHECKPOINT_SHA256=$REMOTE_CK_SHA" >> "$CONFIG_FILE"
else
    echo "# CHECKPOINT_SHA256=   # (set by ./refresh.sh when online)" >> "$CONFIG_FILE"
fi
if [[ "$HALOGEN_VISION_TOWER" == "1" && -n "$REMOTE_VISION_SHA" ]]; then
    echo "VISION_SHA256=$REMOTE_VISION_SHA" >> "$CONFIG_FILE"
fi

cat >> "$CONFIG_FILE" <<CONFIG_EOF

# Advanced (uncomment to override; see docs/how-it-works.md):
# HALOGEN_CTX=262144
# HALOGEN_MODEL_ID=halogen-qwen3.8-flash-next
# HALOGEN_EXTRA_ENV=                    # extra -e KEY=value pairs for run.sh
CONFIG_EOF

ok "Config written to: $CONFIG_FILE"
CONFIG_WRITTEN=true
echo ""

# ── Fetch phase: image, weights, vision sidecar ──────────────────────────────
info "=== Fetch phase: container image ==="
if podman image exists "$DEFAULT_IMAGE" 2>/dev/null; then
    ok "Image $DEFAULT_IMAGE already present."
else
    if ask_yes_no "  Pull $DEFAULT_IMAGE now?" y; then
        if podman pull "$DEFAULT_IMAGE"; then
            ok "Image pulled."
        else
            warn "Image pull failed. run.sh will pull on first start."
        fi
    else
        echo "  Skipped. ./run.sh downloads it on first start."
    fi
fi
echo ""

# setup used to leave the ~110 GiB to the container's first start. It now
# offers the transfer here, with the SAME command the engine runs for
# HALOGEN_DOWNLOAD (hf download <repo> --local-dir), so a tree fetched here is
# exactly the tree the container would have fetched. It resumes if
# interrupted and needs no GPU, so it can run before the kernel-param reboot.
VISION_FLAG=0
if [[ "$HALOGEN_VISION_TOWER" == "1" ]]; then
    VISION_FLAG=1
fi
WEIGHTS_READY=false

info "=== Fetch phase: weights ==="
WEIGHTS_RC=0
WEIGHTS_STATUS="$(weights_check "$MODELS_DIR" "$VISION_FLAG" remote "$CHECKPOINT_FILE" 2>/dev/null)" || WEIGHTS_RC=$?
if (( WEIGHTS_RC == 0 )); then
    WEIGHTS_READY=true
    ok "Weights present and the expected size in $MODELS_DIR."
else
    echo "  Some weights missing:"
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
    if [[ "$VISION_FLAG" != "1" ]]; then
        echo "  Vision is off, so its sidecar (0.84 GiB) and the unused speed"
        echo "  overlay and MTP head (~4 GiB) are skipped. Re-run setup with"
        echo "  vision on to fetch the sidecar."
        echo ""
    fi
    if [[ "$LOWVRAM" == "true" ]]; then
        echo "  Using the low VRAM model (ht43) and the 8-bit KV cache."
        echo ""
    fi
    # Quote what this download actually fetches: files already on disk at the
    # right size (the shared lookup table, the vision sidecar) are not in it.
    REMAINING_GIB="$(weights_remaining_gib "$MODELS_DIR" "$VISION_FLAG" "$CHECKPOINT_FILE")"
    if (( REMAINING_GIB == 0 )); then
        REMAINING_GIB="$QUANT_DOWNLOAD_GIB"
    fi
    if ask_yes_no "  Download the missing weights now (~${REMAINING_GIB} GiB)?" y; then
        # Re-check space: the gate above ran before the image pull.
        avail="$(disk_avail_gib "$MODELS_DIR" 2>/dev/null)" || avail=""
        if [[ -n "$avail" ]] && (( avail < DISK_MIN_GIB )); then
            warn "Only ${avail} GiB free. Free some space, then run ./setup.sh again."
        else
            if hf_download_models "$MODELS_DIR" "$DEFAULT_IMAGE" "$VISION_FLAG" "$CHECKPOINT_FILE"; then
                ok "Download finished."
                WEIGHTS_RC=0
                WEIGHTS_STATUS="$(weights_check "$MODELS_DIR" "$VISION_FLAG" remote "$CHECKPOINT_FILE" 2>/dev/null)" || WEIGHTS_RC=$?
                if (( WEIGHTS_RC == 0 )); then
                    WEIGHTS_READY=true
                    ok "Model downloaded."
                else
                    warn "Model is incomplete:"
                    while read -r st file detail; do
                        case "$st" in
                            missing)    echo "    missing:    $file" ;;
                            incomplete) echo "    incomplete: $file ($detail)" ;;
                        esac
                    done <<<"$WEIGHTS_STATUS"
                    warn "Run ./setup.sh again to resume."
                fi
            else
                warn "Download didn't finish. Run ./setup.sh again to resume."
            fi
        fi
    else
        warn "Skipped. ./run.sh downloads the model on first start."
    fi
fi
echo ""

# The engine does NOT fetch the vision sidecar itself — with vision on and
# the file missing it refuses to start. Fetch it here (0.84 GiB, verified
# against the repo's current sha256).
if [[ "$HALOGEN_VISION_TOWER" == "1" ]]; then
    info "=== Fetch phase: vision sidecar ==="
    if [[ -f "$MODELS_DIR/$VISION_FILE" ]]; then
        ok "Vision file already present: $MODELS_DIR/$VISION_FILE"
        if [[ -n "$REMOTE_VISION_SHA" ]]; then
            EXISTING_SHA="$(sha256sum "$MODELS_DIR/$VISION_FILE" 2>/dev/null | cut -d' ' -f1)"
            if [[ "$EXISTING_SHA" != "$REMOTE_VISION_SHA" ]]; then
                warn "Vision file is out of date."
                if ask_yes_no "  Re-download it?" y; then
                    hf_fetch_file "$VISION_FILE" "$REMOTE_VISION_SHA" "$MODELS_DIR" || true
                fi
            else
                ok "Vision file is up to date."
            fi
        fi
    elif [[ -n "$REMOTE_VISION_SHA" ]]; then
        if ask_yes_no "  Download the vision file now (0.84 GiB)?" y; then
            hf_fetch_file "$VISION_FILE" "$REMOTE_VISION_SHA" "$MODELS_DIR" || \
                warn "Vision file download failed. Run ./setup.sh again."
        else
            warn "Vision is on, but its file is missing. The server won't start with images enabled."
        fi
    else
        warn "Vision file missing (offline). Fetch it before starting:"
        echo "  hf download $HF_REPO_ID $VISION_FILE --local-dir $MODELS_DIR"
    fi
    echo ""
fi

# ── Summary ──────────────────────────────────────────────────────────────────
echo "============================================"
if [[ "$WEIGHTS_READY" == "true" ]]; then
echo " Setup complete!"
else
echo " Setup complete. The model is not downloaded."
fi
echo "============================================"
echo ""
echo "  Image:      $DEFAULT_IMAGE"
echo "  Checkpoint: $CHECKPOINT_FILE"
if [[ "$WEIGHTS_READY" == "true" ]]; then
echo "  Weights:    $MODELS_DIR (ready)"
else
echo "  Weights:    $MODELS_DIR (not downloaded)"
fi
echo "  Slots:      $HALOGEN_KV_SLOTS"
echo "  Vision:     $([[ "$HALOGEN_VISION_TOWER" == "1" ]] && echo on || echo off)"
if [[ "$HALOGEN_KV8" == "1" ]]; then
echo "  KV cache:   8-bit"
fi
echo "  Bind:       $BIND_HOST:$PORT"
if [[ -n "$API_KEY" ]]; then
echo "  API key:    $API_KEY"
echo "  Send it as Authorization: Bearer $API_KEY (or x-api-key: $API_KEY)."
elif [[ "$BIND_HOST" != "127.0.0.1" ]]; then
echo ""
echo "  WARNING: no API key. Anyone on your network can use it. Add one with ./refresh.sh."
fi
echo ""
echo "  Start:      ./run.sh"
echo "  Stop:       ./stop.sh"
echo "  Update:     ./refresh.sh   (after git pull)"
echo ""
if [[ "$WEIGHTS_READY" == "true" ]]; then
echo "  Start the server with ./run.sh. The first start takes a few minutes."
else
SUMMARY_REMAINING="$(weights_remaining_gib "$MODELS_DIR" "$VISION_FLAG" "$CHECKPOINT_FILE")"
if (( SUMMARY_REMAINING == 0 )); then
SUMMARY_REMAINING="$QUANT_DOWNLOAD_GIB"
fi
echo "  Run ./run.sh to download the model (~${SUMMARY_REMAINING} GiB)."
fi
echo ""

if [[ "$NEEDS_REBOOT" == "true" ]]; then
    echo ""
    echo "============================================"
    if [[ "$BOOT_HANDLED" == "true" ]]; then
        warn "KERNEL PARAMS ADDED — REBOOT REQUIRED"
        echo "============================================"
        echo ""
        echo "  Reboot to activate them."
    else
        warn "KERNEL PARAMS NOT YET APPLIED — REBOOT REQUIRED"
        echo "============================================"
        echo ""
        print_boot_manual
    fi
    echo ""
    echo "  After reboot, verify with:"
    printf '%s\n' "    cat /proc/cmdline | tr ' ' '\\n' | grep -E 'iommu|ttm|amdgpu'"
    echo ""
fi
