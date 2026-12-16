# Provision Ubuntu and Windows WSL

![#f03c15](https://placehold.it/15/f03c15/000000?text=+) **This repo is not general enough for most without modifications.** ![#f03c15](https://placehold.it/15/f03c15/000000?text=+)

> If you are looking for a more general, batteries-included Linux setup, see [Luke Smith's GitHub](https://github.com/LukeSmithxyz/) ([LARBS](https://github.com/LukeSmithxyz/LARBS) / [voidrice](https://github.com/LukeSmithxyz/voidrice)).

## Purpose
Provisioning, dotfiles, and custom keyboard/mouse automation for Ubuntu Desktop and Windows/WSL:

1. Automated package & environment provisioning (`provision.sh`)
2. Config backup/restore utilities (`backup.sh`, `restore.sh`)
3. Kernel-level keyboard & mouse layer remapping (`keyd`) + app-aware desktop hotkeys (`autohotkey`)
4. Hardware & workflow utility scripts (DDC monitor brightness/contrast, audio/Bluetooth switching, media/recording helpers)

> Package selection and configurations are highly **opinionated** with focus on **simplicity**, **zero-distraction visuals**, and **vim-style navigation**:
> - **Ubuntu 26.04 LTS (`ubuntu-26.04-hyprland` branch)**: `Hyprland` (Wayland), `waybar`, `foot`, `rofi` (2.0), `dunst`, `imv`, `zathura`, `mpv`, `ranger`, `keyd`, `fcitx5` (Boshiamy)
> - **Legacy X11 (`master` / `ubuntu-j5005` / `ubuntu-tv` branches)**: `i3`, `i3blocks`, `urxvt`, `sxiv`, `picom`

## Companion Repo
Machine-specific and private configurations (network/netplan, SSH, Bluetooth pairing, `/etc/fstab` bind mounts, browser/app state, and direct partition bootstrap scripts) are managed separately in a companion `../private-dotfiles` repository.

## Directory Structure
- `ubuntu`: Provisioning, configs, and scripts for Ubuntu
  - `apps`: Custom configs/installers (`keyd`, `bash-argsparse`, etc.)
  - `bin`: User utilities (`hypr/`, `window-management/`, `hardware/`, `video/`, `games/`, `lib/`)
  - `.config`: App configs (`hypr`, `waybar`, `foot`, `imv`, `fcitx5`, `keyd`, `rofi`, `dunst`, `ranger`, `mpv`, `zathura`, `systemd/user`, `environment.d`, `hardware`)
  - `.local/lib/bash`: Core bash libraries (`autohotkey`, `vim-tmux-i3-integration`, `source-display-monitor`, `monitor-control`)
- `windows`: Provisioning and configs for Windows / WSL (`Programs/autohotkey.ahk`, shell configs)
- `usage`: Cheat sheets for commands and tool usage
- `diff-ubuntu-windows`: Config diff helpers between Ubuntu and Windows

## Installation (Provision)
1. Go to `ubuntu/` (or `windows/`) and run `./provision.sh`
2. Machine-specific profiles are applied via `./restore.sh <machine>` (e.g., `desktop`)

## Config Backup / Restore
- `backup-dotfiles`: Sync live configs back into this repository
- `restore-dotfiles`: Restore configs from this repository to `$HOME`

Both commands are available on `$PATH` (`~/bin`) after provisioning.

## Keybindings
- Ubuntu (Wayland / Hyprland): see `.config/keyd/`, `.config/hypr/binds.conf`, `.local/lib/bash/autohotkey`, and `bin/activate-hotkeys`
- Windows: see `windows/Programs/autohotkey.ahk`
