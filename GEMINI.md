# Workspace Rules — Public Dotfiles & Provisioning

> Full directory map, provision flow, and patched `keyd` technical details live in `README.md`.

## 1. Active Track & Companion Repo Boundary
- **Active branch**: `ubuntu-26.04-hyprland` — Ubuntu 26.04 LTS Wayland stack (`Hyprland`, `waybar`, `foot`, `rofi` 2.0, `dunst`, `swayimg`, `zathura`, `mpv`, `yazi`, `ranger`, `keyd`, `fcitx5` Boshiamy, `ydotoold`).
- **Legacy branches**: `master`, `ubuntu-j5005`, `ubuntu-tv` (X11 / `i3`, `i3blocks`, `urxvt`, `sxiv`, `picom`). Do not mix X11-only tools into the Hyprland branch.
- **Public repo boundary**: This repository is **public**. NEVER place credentials, private IPs, SSH keys, Bluetooth pairing archives, `/etc/fstab` UUIDs, or machine-specific secrets here — those belong in sibling `../private-dotfiles`.

## 2. Critical Invariants (Do Not Break)
- **Patched `keyd` 2.4.2 (`REL_WHEEL` → `F13`/`F14`)**: `ubuntu/apps/keyboard-config/install.sh` intentionally installs custom-patched `keyd.2.4.2` to `/usr/local/bin/keyd`. NEVER replace it with stock Ubuntu `keyd` (`2.5.0`) unless porting the `DEV_MOUSE_SCROLL` patch, preserving `mback`/`mforward` aliases, and keeping `-2333:6666` (`ydotoold`) excluded in `[ids]` (see `README.md`).
- **Live ↔ Repo sync**: Live `$HOME` configs and this repo sync via `backup-dotfiles` and `restore-dotfiles` (`~/bin`). When editing `ubuntu/.config/` or `ubuntu/bin/`, keep repo and live paths consistent and note whether `restore-dotfiles` / `backup-dotfiles` is needed.
- **Design philosophy**: Prioritize simplicity, zero-distraction visuals, native Wayland crisp scaling (avoid blurry XWayland fallbacks where native Wayland exists), and vim-style navigation. Avoid `snap` packages and heavy daemon bloat.

## 3. Git Policy
- Do not `git commit` or `git push` unless explicitly requested.
