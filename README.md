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
> - **Ubuntu 26.04 LTS (`ubuntu-26.04-hyprland` branch)**: `Hyprland` (Wayland), `waybar`, `foot`, `rofi` (2.0), `dunst`, `swayimg`, `zathura`, `mpv`, `ranger`, `keyd`, `fcitx5` (Boshiamy)
> - **Legacy X11 (`master` / `ubuntu-j5005` / `ubuntu-tv` branches)**: `i3`, `i3blocks`, `urxvt`, `sxiv`, `picom`

## Companion Repo
Machine-specific and private configurations (network/netplan, SSH, Bluetooth pairing, `/etc/fstab` bind mounts, browser/app state, and direct partition bootstrap scripts) are managed separately in a companion `../private-dotfiles` repository.

## Directory Structure
- `ubuntu`: Provisioning, configs, and scripts for Ubuntu
  - `apps`: Custom configs/installers (`keyd`, `bash-argsparse`, etc.)
  - `bin`: User utilities (`hypr/`, `window-management/`, `hardware/`, `video/`, `games/`, `lib/`)
  - `.config`: App configs (`hypr`, `waybar`, `foot`, `fontconfig`, `gtk-3.0`, `gtk-4.0`, `swayimg`, `fcitx5`, `keyd`, `rofi`, `dunst`, `ranger`, `mpv`, `zathura`, `systemd/user`, `environment.d`, `hardware`)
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

## Custom Quirk: Patched `keyd` 2.4.2 (`REL_WHEEL` → `F13`/`F14`)
`ubuntu/apps/keyboard-config/install.sh` intentionally installs the custom-patched binary `ubuntu/apps/keyboard-config/keyd.2.4.2` (`v2.4.2 (b187041-dirty)`) to `/usr/local/bin/keyd` instead of using stock Ubuntu `keyd` (`2.5.0` / `/usr/bin/keyd.rvaiya`):

- **Why**: Upstream `keyd` forwards `DEV_MOUSE_SCROLL` (`REL_WHEEL`) straight to `vkbd_mouse_scroll()` without passing scroll events through keymap layers. Without this patch, mouse scroll-wheel layer bindings (`s2` volume up/down, `s1` half-page scroll, `alt` left/right, `hyperscroll` PageUp/PageDown) will not trigger.
- **How the patch works**: In `src/daemon.c` (`event_handler()` → `DEV_MOUSE_SCROLL`), instead of calling `vkbd_mouse_scroll()`, it injects a press + release of `KEY_F13` (scroll up) or `KEY_F14` (scroll down) into `kbd_process_events()`:
  ```c
  // Replace vkbd_mouse_scroll(vkbd, devev->x, devev->y) in DEV_MOUSE_SCROLL:
  ev.code = (devev->y > 0) ? KEY_F13 : KEY_F14;
  ev.pressed = 1;
  kbd_process_events(kbd, &ev, 1);
  ev.pressed = 0;
  timeout = kbd_process_events(kbd, &ev, 1);
  ```
- **End-to-end scroll chain on Wayland**:
  1. `.config/keyd/mouse/common` aliases `f13 = scrollup` and `f14 = scrolldown` so any mouse gets full layer remapping.
  2. When unbound (normal scroll, or `s1` + scroll in `hyperscroll`), `keyd` passes `F13`/`F14` through to Hyprland.
  3. `.config/hypr/binds.conf` binds XKB keycodes `code:191`/`code:192` (`KEY_F13`/`KEY_F14`) to `ydotool mousemove -w -- 0 1` / `0 -1`.
  4. `.config/keyd/scenarios/*/default.conf` excludes `-2333:6666` (`ydotoold virtual device`) so `keyd` does not re-grab and swallow `ydotool` wheel events.
- **If ever porting to a newer `keyd` (e.g., 2.5+ or ARM)**: Apply the ~5-line `DEV_MOUSE_SCROLL` patch above in `src/daemon.c`, keep `mback`/`mforward` aliases (avoids `keyd 2.5` built-in `mouseback`/`mouseforward` collision), and keep `-2333:6666` in `[ids]`.
