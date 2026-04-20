# nvidia-for-steamos

> Installs proprietary NVIDIA drivers on SteamOS (Arch-based, immutable filesystem)

[![ShellCheck](https://github.com/YOUR_USERNAME/nvidia-for-steamos/actions/workflows/shellcheck.yml/badge.svg)](https://github.com/YOUR_USERNAME/nvidia-for-steamos/actions/workflows/shellcheck.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

---

## Overview

SteamOS uses a read-only, immutable root filesystem. This makes installing third-party drivers — including proprietary NVIDIA drivers — a non-trivial process. `nvidia-for-steamos` automates every step:

1. Temporarily unlocks the read-only rootfs
2. Initialises the pacman keyring
3. Installs `nvidia`, `nvidia-utils`, and `lib32-nvidia-utils`
4. Adds NVIDIA modules to `/etc/mkinitcpio.conf` and rebuilds the initramfs
5. Enables DRM kernel mode-setting in GRUB
6. Re-locks the filesystem

> **Warning**
> Valve OTA updates may re-lock the filesystem and revert driver changes. Re-run this script after major SteamOS updates.

---

## Requirements

| Requirement | Details |
|---|---|
| OS | SteamOS 3.x (Holo / Steam Deck image) |
| GPU | NVIDIA GPU (verified via `lspci`) |
| Privileges | Must be run as `root` (`sudo`) |
| Tools | `steamos-readonly`, `pacman`, `mkinitcpio`, `grub-mkconfig` |

---

## Quick Start

```bash
# 1. Clone the repository
git clone https://github.com/404-not-found129/nvidia_for_steamos.git 
cd nvidia-for-steamos

# 2. Make the script executable
chmod +x install.sh

# 3. Run as root
sudo ./install.sh
```

The script will walk you through every step interactively and ask for confirmation before making any changes.

---

## What the Script Does

### System Checks
- Verifies the OS is SteamOS by reading `/etc/os-release`
- Detects an NVIDIA GPU via `lspci`
- Aborts with a clear error message if either check fails

### Filesystem Handling
```
steamos-readonly disable
```
The rootfs is unlocked for the duration of the install, then re-locked at the end. A `trap` on `EXIT` ensures it is re-locked even if the script crashes.

### Keyring Initialisation
```
pacman-key --init
pacman-key --populate archlinux
```
Required to authenticate packages from the Arch Linux repositories.

### Package Installation
```
pacman -S --noconfirm --needed nvidia nvidia-utils lib32-nvidia-utils
```

### Kernel Module Configuration
The following modules are appended to `MODULES=()` in `/etc/mkinitcpio.conf`:
```
nvidia  nvidia_modeset  nvidia_uvm  nvidia_drm
```
Existing entries are preserved and duplicates are skipped. The initramfs is then rebuilt with `mkinitcpio -P`.

### DRM Kernel Mode-Setting
`nvidia-drm.modeset=1` is appended to `GRUB_CMDLINE_LINUX_DEFAULT` in `/etc/default/grub`, and `grub-mkconfig` regenerates `/boot/grub/grub.cfg`. The script is idempotent — it will not duplicate the parameter on re-runs.

### Backups
Before modifying any configuration file, a timestamped backup is created:
```
/etc/mkinitcpio.conf.bak.20260420183000
/etc/default/grub.bak.20260420183000
```

---

## After Installation

Reboot to load the new kernel modules:

```bash
sudo reboot
```

Verify the driver is loaded:

```bash
nvidia-smi
lsmod | grep nvidia
```

---

## Updating After a SteamOS OTA Update

SteamOS OTA updates reset the rootfs to its factory image, removing installed packages and config changes. Simply re-run the script:

```bash
sudo ./install.sh
```

---

## Uninstalling

To remove the NVIDIA drivers and restore the original configuration:

```bash
sudo steamos-readonly disable

# Remove packages
sudo pacman -Rns nvidia nvidia-utils lib32-nvidia-utils

# Restore config backups (use the most recent timestamp)
sudo cp /etc/mkinitcpio.conf.bak.<TIMESTAMP> /etc/mkinitcpio.conf
sudo cp /etc/default/grub.bak.<TIMESTAMP> /etc/default/grub

# Rebuild initramfs and GRUB
sudo mkinitcpio -P
sudo grub-mkconfig -o /boot/grub/grub.cfg

sudo steamos-readonly enable
sudo reboot
```

---

## Troubleshooting

### System won't boot after installation
Boot into recovery mode and restore the mkinitcpio backup:
```bash
sudo cp /etc/mkinitcpio.conf.bak.<TIMESTAMP> /etc/mkinitcpio.conf
sudo mkinitcpio -P
sudo reboot
```

### `nvidia-smi` not found after reboot
The driver may not have loaded. Check:
```bash
lsmod | grep nvidia
dmesg | grep -i nvidia
```

### Pacman keyring errors
If you see `invalid or corrupted package` errors:
```bash
sudo pacman-key --refresh-keys
sudo pacman -Sy archlinux-keyring
```

---

## Disclaimer

This project is **not affiliated with, endorsed by, or supported by Valve Corporation**. Use at your own risk. Always back up your data before modifying system files.

---

## License

[MIT](LICENSE) © nvidia-for-steamos contributors
# nvidia-for-steamos

> Installs proprietary NVIDIA drivers on SteamOS (Arch-based, immutable filesystem)

[![ShellCheck](https://github.com/YOUR_USERNAME/nvidia-for-steamos/actions/workflows/shellcheck.yml/badge.svg)](https://github.com/YOUR_USERNAME/nvidia-for-steamos/actions/workflows/shellcheck.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

---

## Overview

SteamOS uses a read-only, immutable root filesystem. This makes installing third-party drivers — including proprietary NVIDIA drivers — a non-trivial process. `nvidia-for-steamos` automates every step:

1. Temporarily unlocks the read-only rootfs
2. Initialises the pacman keyring
3. Installs `nvidia`, `nvidia-utils`, and `lib32-nvidia-utils`
4. Adds NVIDIA modules to `/etc/mkinitcpio.conf` and rebuilds the initramfs
5. Enables DRM kernel mode-setting in GRUB
6. Re-locks the filesystem

> **Warning**
> Valve OTA updates may re-lock the filesystem and revert driver changes. Re-run this script after major SteamOS updates.

---

## Requirements

| Requirement | Details |
|---|---|
| OS | SteamOS 3.x (Holo / Steam Deck image) |
| GPU | NVIDIA GPU (verified via `lspci`) |
| Privileges | Must be run as `root` (`sudo`) |
| Tools | `steamos-readonly`, `pacman`, `mkinitcpio`, `grub-mkconfig` |

---

## Quick Start

```bash
# 1. Clone the repository
git clone https://github.com/YOUR_USERNAME/nvidia-for-steamos.git
cd nvidia-for-steamos

# 2. Make the script executable
chmod +x install.sh

# 3. Run as root
sudo ./install.sh
```

The script will walk you through every step interactively and ask for confirmation before making any changes.

---

## What the Script Does

### System Checks
- Verifies the OS is SteamOS by reading `/etc/os-release`
- Detects an NVIDIA GPU via `lspci`
- Aborts with a clear error message if either check fails

### Filesystem Handling
```
steamos-readonly disable
```
The rootfs is unlocked for the duration of the install, then re-locked at the end. A `trap` on `EXIT` ensures it is re-locked even if the script crashes.

### Keyring Initialisation
```
pacman-key --init
pacman-key --populate archlinux
```
Required to authenticate packages from the Arch Linux repositories.

### Package Installation
```
pacman -S --noconfirm --needed nvidia nvidia-utils lib32-nvidia-utils
```

### Kernel Module Configuration
The following modules are appended to `MODULES=()` in `/etc/mkinitcpio.conf`:
```
nvidia  nvidia_modeset  nvidia_uvm  nvidia_drm
```
Existing entries are preserved and duplicates are skipped. The initramfs is then rebuilt with `mkinitcpio -P`.

### DRM Kernel Mode-Setting
`nvidia-drm.modeset=1` is appended to `GRUB_CMDLINE_LINUX_DEFAULT` in `/etc/default/grub`, and `grub-mkconfig` regenerates `/boot/grub/grub.cfg`. The script is idempotent — it will not duplicate the parameter on re-runs.

### Backups
Before modifying any configuration file, a timestamped backup is created:
```
/etc/mkinitcpio.conf.bak.20260420183000
/etc/default/grub.bak.20260420183000
```

---

## After Installation

Reboot to load the new kernel modules:

```bash
sudo reboot
```

Verify the driver is loaded:

```bash
nvidia-smi
lsmod | grep nvidia
```

---

## Updating After a SteamOS OTA Update

SteamOS OTA updates reset the rootfs to its factory image, removing installed packages and config changes. Simply re-run the script:

```bash
sudo ./install.sh
```

---

## Uninstalling

To remove the NVIDIA drivers and restore the original configuration:

```bash
sudo steamos-readonly disable

# Remove packages
sudo pacman -Rns nvidia nvidia-utils lib32-nvidia-utils

# Restore config backups (use the most recent timestamp)
sudo cp /etc/mkinitcpio.conf.bak.<TIMESTAMP> /etc/mkinitcpio.conf
sudo cp /etc/default/grub.bak.<TIMESTAMP> /etc/default/grub

# Rebuild initramfs and GRUB
sudo mkinitcpio -P
sudo grub-mkconfig -o /boot/grub/grub.cfg

sudo steamos-readonly enable
sudo reboot
```

---

## Troubleshooting

### System won't boot after installation
Boot into recovery mode and restore the mkinitcpio backup:
```bash
sudo cp /etc/mkinitcpio.conf.bak.<TIMESTAMP> /etc/mkinitcpio.conf
sudo mkinitcpio -P
sudo reboot
```

### `nvidia-smi` not found after reboot
The driver may not have loaded. Check:
```bash
lsmod | grep nvidia
dmesg | grep -i nvidia
```

### Pacman keyring errors
If you see `invalid or corrupted package` errors:
```bash
sudo pacman-key --refresh-keys
sudo pacman -Sy archlinux-keyring
```

---

## Disclaimer

This project is **not affiliated with, endorsed by, or supported by Valve Corporation**. Use at your own risk. Always back up your data before modifying system files.

---

## License

[MIT](LICENSE) © nvidia-for-steamos contributors
