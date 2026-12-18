---
name: macos-omniwm-dev
description: >-
  Pitfall reference, architectural invariants, and live verification runbook for
  developing, tuning, or debugging the macOS OmniWM, OmniShell widget,
  Karabiner-Elements, Ghostty, Vim-i3, Yazi, mpv, and Swift AX/multitouch
  stack in dotfiles/macos/. Activate whenever editing or troubleshooting any
  file under macos/.
---

# macOS OmniWM Stack Development & Pitfall Runbook

See also `macos/FRAGILE_NOTES.md` for component fragility tiers and recovery commands.

## 1. OmniWM Luau & IPC Pitfalls (Do Not Repeat)

- **Timer minimum**: `wm.timer` enforces `everySeconds >= 1` (`< 1` throws a runtime Lua error). Never use sub-second Luau timers; offload fast serialized state transitions to `vivaldi-ui-worker`.
- **Workspace IDs & `shell set` keys**: `workspaces[].id` must be valid UUID strings. Keys passed to `omniwmctl shell set` / `wm.shell.set` may only contain `[A-Za-z0-9_]` (sanitize monitor names first).
- **Layout & move command semantics**:
  - `cmd.move(...)` in Dwindle joins/consumes windows into stacked groups — use **`cmd.moveColumn(...)`** (`omniwmctl command move-column`) to swap split tiles or reorder Niri columns.
  - Linux `Alt + s` (Stacked `niri` 100% ↔ Split `dwindle`) maps to **`cmd.toggleWorkspaceLayout()`**, NOT `cmd.toggleColumnTabbed()`.
  - Returning from `niri` stacked mode to `dwindle` split (`Left Cmd + a`) must call `cmd.expandContainerToAvailablePrimarySpan()` + `cmd.setWorkspaceLayout("dwindle")` — NOT `cmd.cycleSize("forward")` (which shrinks to 50% centered).
- **Multi-purpose bundle IDs (`com.mitchellh.ghostty`)**: NEVER put `wm.rule` `assignToWorkspace` on `com.mitchellh.ghostty` (it hijacks `Left Cmd + Return` terminals to WS 3 `File`). Route Ghostty windows dynamically in `window.open` via `pendingTermTargetWs`, `pendingYaziLaunchUntil`, and `isYaziWindow`.
- **Native Menu Bar vs `overlappingMenuBar`**: Calling `toggle-workspace-bar` makes OmniWM restore macOS's native Menu Bar even when System Settings is set to Always Hide. For immersive fullscreen (`mpv`, Vivaldi YouTube), switch to the `shell/blank` profile (`solidBlackBackground = true` + 0×0 `control-center`).
- **Native Fullscreen Spaces**: OmniWM `cmd.toggleFullscreen()` fails with `not found` when a window is already inside a macOS native Fullscreen Space. Toggle native fullscreen via `vivaldi-ui-worker` writing `AXFullScreen` directly.
- **No symlinks in `~/.config/omniwm/shell/`**: `ShellDirectoryObservation.sync()` hardcodes `<= 32` watched path components; symlinks overflow this cap and silently degrade FSEvents into 1 Hz full-tree polling (~7.6% idle CPU vs ~0.1% with physical copies). Always copy via `restore-dotfiles`.
- **Forked OmniShell widgets**: `~/.config/omniwm/shell/{default,blank}/lib` is copied from `OmniWM.app/.../ShellDefault/lib`. After `brew upgrade omniwm`, verify `shell-widgets` has zero failures and diff against upstream `ShellDefault/`.

## 2. Ghostty, Vim 9.1 & Zsh Pitfalls

- **Borderless Ghostty window close**: `window-decoration = none` removes `AXCloseButton`, causing OmniWM `wm.dispatch("window", "close", id)` to fail. Use `closeGhosttySafely()` (`/bin/kill -TERM <pid>` for single-window Ghostty PIDs, `pcall` fallback otherwise).
- **Vim 9.1 + Kitty keyboard protocol**: Under `TERM=xterm-ghostty`, macOS Vim 9.1 enables Kitty CSI u (`<M-h>`), bypassing legacy `<Esc>h` mappings. Always map BOTH `<M-...>` and `<Esc>...` (for bare Ghostty AND tmux).
- **No synchronous `system()` in Vim navigation**: Calling `system()` toggles Kitty protocol off and re-enables TTY `ECHO`, causing Ghostty FocusOut (`\e[O`) to echo `^[[O` onto the screen during rapid window switching. Always use async `job_start(..., {'in_io':'null','out_io':'null','err_io':'null'})`.
- **Vim `winlayout()` traversal**: Check `type(l:node) == v:t_string` before comparing against `'leaf'` to avoid `E691: Can only compare List with List` inside `:vsplit`.
- **Ghostty reflow & resize overlay**: Ghostty treats BCE-colored `\e[K` cells as content and wraps them on split shrink (avoid full-width BCE prompt bars). Keep `resize-overlay = never` in `config.ghostty`.
- **Seamless WS 2 (`Term`) last-window close**: Open the replacement Ghostty *before* closing the last WS 2 window (`MOD .. "Grave"` + top-level `zshexit` hook) so WS 2 never goes empty and macOS never flashes WS 1 (`Web`).

## 3. macOS Platform, Accessibility, Vivaldi & Karabiner Pitfalls

- **TCC Accessibility inheritance**: `vivaldi-ui-worker` MUST be spawned by `OmniWM.app` (`--ensure` singleton) to inherit Accessibility (`trusted=true`). Never leave a manually terminal-launched worker running.
- **Authoritative state over heuristics**:
  - Detect Vivaldi native fullscreen via Chromium `chrome.windows.get(w).state === "fullscreen"`, NOT `outerHeight >= screen.height` (MacBook notch keeps both heights at `803`).
  - Do not rely on `AXTitleChanged` while Vivaldi `Hide UI` is active (Vivaldi suppresses it); use the Native Messaging bridge → serialized Unix socket (`/tmp/vivaldi_ui.sock`).
  - Detect Notification Center drawer via drawer-specific AX controls (`widget-editor-button` / `xmark`) + re-entrancy lock, NOT `!ncWindows.isEmpty` (floating toast banners also create `AXWindow`).
- **macOS Liquid Glass & SIP boundaries**: With SIP enabled, external WMs cannot remove standard app titlebars or inner 1px dark-mode borders (WM outer `borders` draw off-screen on full-bleed windows). Report this OS boundary directly instead of trying outer-border workarounds.
- **Zero-overhead defaults**: Prefer macOS native features (`Black.png` + `CreateDesktop=false` = 0 MB RAM) and on-demand sampling (`IOReport` active only while Dashboard popout is open = 0.0% idle CPU) over persistent overlay/polling daemons.
- **Karabiner layering**:
  - Keep `variable_unless: caps_layer == 1` on `Left Cmd` WM manipulators so `Caps + Left Cmd + hjkl` still passes to `caps_layer`.
  - Keep Ghostty-only close overrides (`Left Cmd + w` / `Left Cmd + Caps` → `MOD + Grave`) scoped by `frontmost_application_if` so WS 3 Yazi is not killed.
  - Always sync `karabiner.json` as a real file with `chmod 600` (Karabiner GUI atomic saves break symlinks).

## 4. Mandatory Sync & Live Verification Checklist

Run the applicable steps **yourself** before reporting completion — never ask the user to restart or verify manually:

1. **Sync repo ↔ live `$HOME`**:
   - Run `restore-dotfiles` (or copy changed files to live path and confirm `backup-dotfiles --dry-run` shows zero diff).
2. **Validate configs before reload**:
   - `karabiner.json`: `python3 -m json.tool ~/.config/karabiner/karabiner.json > /dev/null && stat -f '%Lp' ~/.config/karabiner/karabiner.json` (expect `600`).
   - `config.ghostty`: `ghostty +validate-config`.
   - Swift helpers changed: rebuild via `~/code/dotfiles/macos/provision.sh --skip-brew` (or compile target binary and restart worker).
3. **Restart & verify OmniWM live** (required after `init.luau`, `settings.luau`, or Swift helper edits; widget-only edits hot-reload via FSEvents):
   ```bash
   ~/.local/bin/omniwm-mode restart
   omniwmctl ping                                              # expect: pong
   ~/.local/bin/vivaldi-fs-host --status                       # expect: trusted=true
   omniwmctl query shell-widgets | jq '{
     problems: .result.payload.problems,
     bad: [.result.payload.widgets[] | select(.state != "loaded")]
   }'                                                          # expect: [], []
   ```
4. **Edge-case functional tests when touching specific subsystems**:
   - **Vim nav/resize**: Test in a real `TERM=xterm-ghostty` PTY with BOTH single-window and `:vsplit` layouts (verify zero Vim errors and zero `^[[O` leaks).
   - **Zsh bindings**: Verify `zsh -ic 'bindkey'` shows expected sequences.
   - **Swift AX / Notification actions**: Verify against real live window/notification state (not empty state).
