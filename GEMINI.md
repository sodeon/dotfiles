# Workspace Rules — Public Dotfiles & Provisioning

> Full directory map, provision flow, and patched `keyd` technical details live in `README.md`.

## 1. Active Track & Companion Repo Boundary
- **Active branch**: `ubuntu-26.04` (merged into `master`, tagged `ubuntu-26.04-hyprland`) — Ubuntu 26.04 LTS Wayland stack (`Hyprland`, `waybar`, `foot`, `rofi` 2.0, `dunst`, `swayimg`, `zathura`, `mpv`, `yazi`, `ranger`, `keyd`, `fcitx5` Boshiamy, `ydotoold`).
- **macOS track (`macos/`)**: Apple Silicon macOS tiling stack (`OmniWM`, forked `OmniShell` widgets, `Karabiner-Elements`, `Ghostty`, `Yazi`, `mpv`, `Vim`, and Swift helpers `vivaldi-ui-worker`, `vivaldi-fs-host`, `trackpad-mru-swipe`, `peek-status`). Provisioned by `macos/provision.sh` and synced via `backup-dotfiles` / `restore-dotfiles`.
- **Legacy branches**: `ubuntu-desktop`, `ubuntu-j5005`, `ubuntu-tv` (X11 / `i3`, `i3blocks`, `urxvt`, `sxiv`, `picom`). Do not mix X11-only tools into the Hyprland branch.
- **Public repo boundary**: This repository is **public**. NEVER place credentials, private IPs, SSH keys, Bluetooth pairing archives, `/etc/fstab` UUIDs, or machine-specific secrets here — those belong in sibling `../private-dotfiles`.

## 2. Critical Invariants (Do Not Break)
- **Patched `keyd` 2.4.2 (`REL_WHEEL` → `F13`/`F14`)**: `ubuntu/apps/keyboard-config/install.sh` intentionally installs custom-patched `keyd.2.4.2` to `/usr/local/bin/keyd`. NEVER replace it with stock Ubuntu `keyd` (`2.5.0`) unless porting the `DEV_MOUSE_SCROLL` patch, preserving `mback`/`mforward` aliases, and keeping `-2333:6666` (`ydotoold`) excluded in `[ids]` (see `README.md`).
- **Live ↔ Repo sync (Ubuntu & macOS)**: Live `$HOME` configs and this repo sync via `backup-dotfiles` and `restore-dotfiles`. On macOS, **NEVER create symlinks inside `~/.config/omniwm/shell/` or for `~/.config/karabiner/karabiner.json`** — use physical file copies (`restore-dotfiles`, mode `600` for `karabiner.json`). Symlinks in `shell/` exceed OmniWM's hardcoded 32-path `ShellDirectoryObservation` limit (causing ~7.6% idle CPU polling), and Karabiner GUI atomic saves break symlinks.
- **macOS self-restart & live verification**: After editing `macos/.config/omniwm/init.luau`, `settings.luau`, `shell/` widgets, or Swift helpers, sync to live `$HOME`, run `~/.local/bin/omniwm-mode restart` yourself (do not ask the user to restart), and verify live (`omniwmctl ping`, `shell-widgets` `problems: []`, `vivaldi-fs-host --status` `trusted=true`, `backup-dotfiles --dry-run` clean). Load the `macos-omniwm-dev` skill for full OmniWM/Ghostty/Karabiner/Vim pitfalls and runbooks.
- **Design philosophy**: Prioritize simplicity, zero-distraction visuals, native Wayland crisp scaling (avoid blurry XWayland fallbacks where native Wayland exists), and vim-style navigation. Avoid `snap` packages and heavy daemon bloat.

## 3. Git Policy
- Do not `git commit` or `git push` unless explicitly requested.
