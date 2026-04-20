#!/usr/bin/env bash
# =============================================================================
# nvidia-for-steamos — NVIDIA Driver Installer for SteamOS (Arch-based)
# =============================================================================
#
# MIT License
#
# Copyright (c) 2026 nvidia-for-steamos contributors
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.
#
# =============================================================================
# Version:  1.0.0
# Author:   nvidia-for-steamos contributors
# Repo:     https://github.com/YOUR_USERNAME/nvidia-for-steamos
#
# Usage:
#   chmod +x install.sh
#   sudo ./install.sh
#
# Description:
#   Installs the latest proprietary NVIDIA drivers on SteamOS (Arch-based,
#   immutable filesystem). Temporarily unlocks the read-only rootfs, installs
#   packages via pacman, wires up kernel modules in mkinitcpio, and enables
#   DRM kernel mode-setting in GRUB.
#
# Tested on:
#   SteamOS 3.x (Holo / Steam Deck image)
#
# WARNING:
#   Valve's OTA updates may re-lock the filesystem and overwrite these changes.
#   Re-run this script after each major SteamOS update.
# =============================================================================

set -euo pipefail

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------
readonly SCRIPT_VERSION="1.0.0"
readonly SCRIPT_NAME="nvidia-for-steamos"
readonly MKINITCPIO_CONF="/etc/mkinitcpio.conf"
readonly GRUB_DEFAULT="/etc/default/grub"
readonly GRUB_CMDLINE_KEY="GRUB_CMDLINE_LINUX_DEFAULT"
readonly NVIDIA_DRM_PARAM="nvidia-drm.modeset=1"
# Modules to inject into initramfs (order matters for DRM)
readonly NVIDIA_MODULES=(nvidia nvidia_modeset nvidia_uvm nvidia_drm)

# ---------------------------------------------------------------------------
# Terminal colors via tput (gracefully degrade if tput is unavailable)
# ---------------------------------------------------------------------------
if command -v tput &>/dev/null && tput setaf 1 &>/dev/null; then
    RED=$(tput setaf 1)
    GREEN=$(tput setaf 2)
    YELLOW=$(tput setaf 3)
    CYAN=$(tput setaf 6)
    BOLD=$(tput bold)
    RESET=$(tput sgr0)
else
    RED="" GREEN="" YELLOW="" CYAN="" BOLD="" RESET=""
fi

# ---------------------------------------------------------------------------
# Logging helpers
# ---------------------------------------------------------------------------
info()    { printf "%s[INFO]%s  %s\n"    "${CYAN}"   "${RESET}" "$*"; }
success() { printf "%s[OK]%s    %s\n"    "${GREEN}"  "${RESET}" "$*"; }
warn()    { printf "%s[WARN]%s  %s\n"    "${YELLOW}" "${RESET}" "$*" >&2; }
error()   { printf "%s[ERROR]%s %s\n"    "${RED}"    "${RESET}" "$*" >&2; }
fatal()   { error "$*"; exit 1; }
banner()  { printf "\n%s%s==> %s%s\n\n" "${BOLD}" "${CYAN}" "$*" "${RESET}"; }

# ---------------------------------------------------------------------------
# Cleanup / rollback on unexpected exit
# ---------------------------------------------------------------------------
_cleanup() {
    local exit_code=$?
    if [[ $exit_code -ne 0 ]]; then
        warn "Script exited with code ${exit_code}."
        warn "Re-enabling the read-only filesystem for safety..."
        steamos-readonly enable 2>/dev/null || true
    fi
}
trap _cleanup EXIT

# ---------------------------------------------------------------------------
# Privilege check
# ---------------------------------------------------------------------------
check_root() {
    if [[ $EUID -ne 0 ]]; then
        fatal "This script must be run as root. Try: sudo ${BASH_SOURCE[0]}"
    fi
}

# ---------------------------------------------------------------------------
# System compatibility checks
# ---------------------------------------------------------------------------
check_steamos() {
    banner "Checking System Compatibility"

    # SteamOS ships /etc/os-release with ID=steamos
    if [[ -f /etc/os-release ]]; then
        # shellcheck source=/dev/null
        source /etc/os-release
        if [[ "${ID:-}" != "steamos" ]]; then
            fatal "This script is designed for SteamOS only. Detected OS: ${ID:-unknown}"
        fi
        info "Detected OS: ${PRETTY_NAME:-SteamOS}"
    else
        fatal "/etc/os-release not found. Cannot verify OS identity."
    fi

    # Confirm steamos-readonly is present (core SteamOS tool)
    if ! command -v steamos-readonly &>/dev/null; then
        fatal "'steamos-readonly' not found. Is this a genuine SteamOS installation?"
    fi
    success "SteamOS confirmed."
}

check_nvidia_gpu() {
    info "Scanning for NVIDIA GPU..."

    # lspci is in pciutils; it is present on SteamOS by default
    if ! command -v lspci &>/dev/null; then
        warn "'lspci' not found (pciutils). Skipping GPU auto-detection."
        warn "Proceeding under the assumption that an NVIDIA GPU is present."
        return
    fi

    if ! lspci | grep -qi "NVIDIA"; then
        fatal "No NVIDIA GPU detected via lspci. Aborting to avoid breaking your system."
    fi

    local gpu_line
    gpu_line=$(lspci | grep -i "NVIDIA" | head -n1)
    success "NVIDIA GPU detected: ${gpu_line}"
}

# ---------------------------------------------------------------------------
# User warning / consent prompt
# ---------------------------------------------------------------------------
prompt_user_consent() {
    banner "Important Warning"

    printf "%s" "${YELLOW}"
    cat <<'EOF'
  This script will make the following system-level changes:

    1. Temporarily unlock the SteamOS read-only root filesystem
    2. Reinitialise the pacman keyring and trust the Arch Linux keyring
    3. Install: nvidia, nvidia-utils, lib32-nvidia-utils
    4. Add NVIDIA modules to /etc/mkinitcpio.conf and rebuild initramfs
    5. Append 'nvidia-drm.modeset=1' to GRUB_CMDLINE_LINUX_DEFAULT
    6. Run 'grub-mkconfig' to regenerate the GRUB configuration

  RISKS:
    - SteamOS OTA updates may re-lock the filesystem and revert these changes.
    - Incorrect kernel module config can prevent the system from booting.
    - This script is NOT officially supported by Valve.

  A full system backup is strongly recommended before continuing.
EOF
    printf "%s\n" "${RESET}"

    read -r -p "${BOLD}Do you want to continue? [yes/NO]: ${RESET}" response
    case "${response,,}" in
        yes) success "Consent given. Proceeding..." ;;
        *)   info "Aborted by user."; exit 0 ;;
    esac
}

# ---------------------------------------------------------------------------
# Filesystem unlock
# ---------------------------------------------------------------------------
unlock_filesystem() {
    banner "Unlocking Read-Only Filesystem"
    info "Running: steamos-readonly disable"
    steamos-readonly disable
    success "Root filesystem is now writable."
}

# ---------------------------------------------------------------------------
# Pacman keyring initialisation
# ---------------------------------------------------------------------------
init_keyring() {
    banner "Initialising Pacman Keyring"

    info "Initialising keyring..."
    pacman-key --init

    info "Populating Arch Linux keyring..."
    pacman-key --populate archlinux

    success "Pacman keyring ready."
}

# ---------------------------------------------------------------------------
# Package installation
# ---------------------------------------------------------------------------
install_nvidia_packages() {
    banner "Installing NVIDIA Packages"

    info "Synchronising package databases..."
    pacman -Sy --noconfirm

    local packages=(nvidia nvidia-utils lib32-nvidia-utils)
    info "Installing: ${packages[*]}"
    pacman -S --noconfirm --needed "${packages[@]}"

    success "NVIDIA packages installed."
}

# ---------------------------------------------------------------------------
# mkinitcpio — add NVIDIA modules to initramfs
# ---------------------------------------------------------------------------
configure_initramfs() {
    banner "Configuring Initramfs (mkinitcpio)"

    if [[ ! -f "${MKINITCPIO_CONF}" ]]; then
        fatal "${MKINITCPIO_CONF} not found. Cannot configure initramfs."
    fi

    # Create a timestamped backup before touching the file
    local backup="${MKINITCPIO_CONF}.bak.$(date +%Y%m%d%H%M%S)"
    cp "${MKINITCPIO_CONF}" "${backup}"
    info "Backup created: ${backup}"

    # Extract the current MODULES=(…) value
    local current_modules
    current_modules=$(grep -E '^MODULES=\(' "${MKINITCPIO_CONF}" \
                      | sed 's/MODULES=(\(.*\))/\1/')

    # Build a deduplicated list: existing modules + NVIDIA modules
    local -A seen
    local new_modules=()

    for mod in ${current_modules}; do
        if [[ -z "${seen[$mod]+_}" ]]; then
            seen[$mod]=1
            new_modules+=("$mod")
        fi
    done

    for mod in "${NVIDIA_MODULES[@]}"; do
        if [[ -z "${seen[$mod]+_}" ]]; then
            seen[$mod]=1
            new_modules+=("$mod")
            info "Adding module: ${mod}"
        else
            info "Module already present, skipping: ${mod}"
        fi
    done

    local new_modules_str
    new_modules_str="${new_modules[*]}"

    # Replace the MODULES line in-place (use a temp file for portability)
    local tmp
    tmp=$(mktemp)
    sed "s|^MODULES=(.*)$|MODULES=(${new_modules_str})|" \
        "${MKINITCPIO_CONF}" > "${tmp}"
    mv "${tmp}" "${MKINITCPIO_CONF}"

    success "mkinitcpio.conf updated: MODULES=(${new_modules_str})"

    info "Regenerating initramfs for all presets (mkinitcpio -P)..."
    mkinitcpio -P
    success "Initramfs rebuilt."
}

# ---------------------------------------------------------------------------
# GRUB — enable DRM kernel mode-setting
# ---------------------------------------------------------------------------
configure_grub() {
    banner "Configuring GRUB (DRM Kernel Mode-Setting)"

    if [[ ! -f "${GRUB_DEFAULT}" ]]; then
        fatal "${GRUB_DEFAULT} not found. Cannot configure GRUB."
    fi

    local backup="${GRUB_DEFAULT}.bak.$(date +%Y%m%d%H%M%S)"
    cp "${GRUB_DEFAULT}" "${backup}"
    info "Backup created: ${backup}"

    # Read the current value of GRUB_CMDLINE_LINUX_DEFAULT
    local current_cmdline
    current_cmdline=$(grep -E "^${GRUB_CMDLINE_KEY}=" "${GRUB_DEFAULT}" \
                      | sed "s/^${GRUB_CMDLINE_KEY}=\"//;s/\"$//")

    if echo "${current_cmdline}" | grep -q "${NVIDIA_DRM_PARAM}"; then
        info "'${NVIDIA_DRM_PARAM}' is already present in ${GRUB_CMDLINE_KEY}. Skipping."
    else
        local new_cmdline="${current_cmdline} ${NVIDIA_DRM_PARAM}"
        # Trim leading whitespace if the original value was empty
        new_cmdline="${new_cmdline# }"

        local tmp
        tmp=$(mktemp)
        sed "s|^${GRUB_CMDLINE_KEY}=.*$|${GRUB_CMDLINE_KEY}=\"${new_cmdline}\"|" \
            "${GRUB_DEFAULT}" > "${tmp}"
        mv "${tmp}" "${GRUB_DEFAULT}"

        success "Appended '${NVIDIA_DRM_PARAM}' to ${GRUB_CMDLINE_KEY}."
    fi

    info "Regenerating GRUB configuration..."
    grub-mkconfig -o /boot/grub/grub.cfg
    success "GRUB configuration updated."
}

# ---------------------------------------------------------------------------
# Re-lock filesystem
# ---------------------------------------------------------------------------
relock_filesystem() {
    banner "Re-locking Read-Only Filesystem"
    steamos-readonly enable
    success "Root filesystem is read-only again."
}

# ---------------------------------------------------------------------------
# Reboot prompt
# ---------------------------------------------------------------------------
prompt_reboot() {
    banner "Installation Complete"

    printf "%s" "${GREEN}"
    cat <<'EOF'
  All changes have been applied successfully:

    [✓] NVIDIA packages installed
    [✓] Kernel modules added to initramfs
    [✓] DRM mode-setting enabled in GRUB
    [✓] Root filesystem re-locked

  A reboot is REQUIRED to load the new NVIDIA kernel modules.
EOF
    printf "%s\n" "${RESET}"

    read -r -p "${BOLD}Reboot now? [yes/NO]: ${RESET}" response
    case "${response,,}" in
        yes)
            info "Rebooting in 5 seconds... (Ctrl-C to cancel)"
            sleep 5
            reboot
            ;;
        *)
            warn "Reboot skipped. Remember to reboot before using your NVIDIA GPU."
            ;;
    esac
}

# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------
main() {
    clear
    printf "%s%s\n" "${BOLD}" "${CYAN}"
    cat <<EOF
  ╔══════════════════════════════════════════════════════╗
  ║        nvidia-for-steamos  v${SCRIPT_VERSION}                   ║
  ║   NVIDIA Driver Installer for SteamOS (Arch-based)  ║
  ╚══════════════════════════════════════════════════════╝
EOF
    printf "%s\n\n" "${RESET}"

    check_root
    check_steamos
    check_nvidia_gpu
    prompt_user_consent

    unlock_filesystem
    init_keyring
    install_nvidia_packages
    configure_initramfs
    configure_grub
    relock_filesystem

    prompt_reboot
}

main "$@"
