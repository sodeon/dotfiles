#!/usr/bin/env bash
set -euo pipefail

# Single-command macOS OmniWM & dotfiles provisioner (idempotent).
# Restores Homebrew packages, symlinks all public configs, compiles Swift helpers,
# installs the LaunchAgent, applies macOS defaults, and restores optional private-dotfiles items.
#
# Usage:
#   ./macos/provision.sh [--skip-brew] [--skip-start]

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "ERROR: macos/provision.sh is for macOS only." >&2
    exit 1
fi

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:${PATH:-}"

SKIP_BREW=0
SKIP_START=0
for arg in "$@"; do
    case "$arg" in
        --skip-brew)  SKIP_BREW=1 ;;
        --skip-start) SKIP_START=1 ;;
        -h|--help)
            sed -n '3,10p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
PRIVATE_MACOS_DIR="$(cd "$REPO_ROOT/.." && pwd)/private-dotfiles/macos"
TS="$(date '+%Y%m%d-%H%M%S')"

log()  { printf "\n==> %s\n" "$*"; }
ok()   { printf "  [OK] %s\n" "$*"; }
warn() { printf "  [WARN] %s\n" "$*" >&2; }

link_item() {
    local src="$1"
    local dst="$2"
    mkdir -p "$(dirname "$dst")"
    if [[ -L "$dst" && "$(readlink "$dst")" == "$src" ]]; then
        return 0
    fi
    if [[ -e "$dst" && ! -L "$dst" ]]; then
        mv "$dst" "${dst}.bak.${TS}"
        warn "Backed up existing $dst -> ${dst}.bak.${TS}"
    fi
    ln -sfn "$src" "$dst"
    ok "Linked $dst -> $src"
}

copy_if_changed() {
    local src="$1"
    local dst="$2"
    local mode="${3:-644}"
    mkdir -p "$(dirname "$dst")"
    if [[ -f "$dst" && ! -L "$dst" ]] && cmp -s "$src" "$dst"; then
        chmod "$mode" "$dst"
        return 0
    fi
    if [[ -e "$dst" && ! -L "$dst" ]]; then
        cp -p "$dst" "${dst}.bak.${TS}"
        warn "Backed up existing $dst -> ${dst}.bak.${TS}"
    fi
    rm -f "$dst"
    cp "$src" "$dst"
    chmod "$mode" "$dst"
    ok "Installed $dst"
}

# ------------------------------------------------------------------------------
# 1. Preflight & Homebrew packages
# ------------------------------------------------------------------------------
log "1. Checking toolchain & Homebrew packages"

if ! command -v swiftc >/dev/null 2>&1; then
    echo "ERROR: swiftc not found. Install Xcode Command Line Tools first: xcode-select --install" >&2
    exit 1
fi

if [[ "$SKIP_BREW" == "0" ]]; then
    if ! command -v brew >/dev/null 2>&1; then
        echo "ERROR: Homebrew not found. Install from https://brew.sh or pass --skip-brew." >&2
        exit 1
    fi

    FORMULAE=(tmux yazi mpv ffmpeg jq fd ripgrep fzf zoxide switchaudio-osx)
    for pkg in "${FORMULAE[@]}"; do
        if ! brew list --formula "$pkg" >/dev/null 2>&1; then
            brew install "$pkg"
            ok "Installed formula: $pkg"
        fi
    done

    install_cask_if_app_missing() {
        local cask="$1"
        local app_path="$2"
        if [[ ! -d "$app_path" ]] && ! brew list --cask "$cask" >/dev/null 2>&1; then
            brew install --cask "$cask"
            ok "Installed cask: $cask"
        fi
    }
    install_cask_if_app_missing "omniwm" "/Applications/OmniWM.app"
    install_cask_if_app_missing "ghostty" "/Applications/Ghostty.app"
    install_cask_if_app_missing "karabiner-elements" "/Applications/Karabiner-Elements.app"
    ok "Homebrew dependencies verified"
else
    ok "Skipped Homebrew installs (--skip-brew)"
fi

# ------------------------------------------------------------------------------
# 2. Seed OmniWM default shell libs & symlink all public configs
# ------------------------------------------------------------------------------
log "2. Symlinking public configs"

OMNI_SHELL_SRC="/Applications/OmniWM.app/Contents/Resources/OmniWM_OmniWM.bundle/Contents/Resources/ShellDefault"
OMNI_SHELL_DST="$HOME/.config/omniwm/shell/default"
if [[ -d "$OMNI_SHELL_SRC" && ! -d "$OMNI_SHELL_DST/lib" ]]; then
    mkdir -p "$OMNI_SHELL_DST"
    cp -R "$OMNI_SHELL_SRC/." "$OMNI_SHELL_DST/"
    ok "Seeded ~/.config/omniwm/shell/default from OmniWM.app"
fi

# OmniWM core configs (outside shell/, safe to symlink)
link_item "$SCRIPT_DIR/.config/omniwm/settings.luau" "$HOME/.config/omniwm/settings.luau"
link_item "$SCRIPT_DIR/.config/omniwm/init.luau"     "$HOME/.config/omniwm/init.luau"

# OmniWM shell profiles & forked widgets: MUST be regular copies (NOT symlinks)!
# OmniWM's ShellDirectoryObservation caps (4 + sum(symlink.pathComponents.count) + shallowDirs) <= 32;
# even 3 symlinks under ~/.config/omniwm/shell/ overflow 32 and fall back to 1 Hz full-tree polling (~7.6% idle CPU).
copy_dir_files() {
    local src_dir="$1"
    local dst_dir="$2"
    if [[ -L "$dst_dir" ]]; then
        rm -f "$dst_dir"
    fi
    mkdir -p "$dst_dir"
    local f fname
    for f in "$src_dir/"*.luau; do
        [[ -f "$f" ]] || continue
        fname="$(basename "$f")"
        copy_if_changed "$f" "$dst_dir/$fname" 644
    done
}

copy_if_changed "$SCRIPT_DIR/.config/omniwm/shell/default/shell.luau" "$HOME/.config/omniwm/shell/default/shell.luau" 644
copy_if_changed "$SCRIPT_DIR/.config/omniwm/shell/blank/shell.luau"   "$HOME/.config/omniwm/shell/blank/shell.luau"   644

# Ensure blank profile has real copies of lib/ and control-center/ (0x0 anchor for 3-finger gestures in fullscreen)
copy_dir_files "$HOME/.config/omniwm/shell/default/lib"                  "$HOME/.config/omniwm/shell/blank/lib"
copy_dir_files "$SCRIPT_DIR/.config/omniwm/shell/widgets/control-center" "$HOME/.config/omniwm/shell/blank/widgets/control-center"

# Forked OmniShell widgets (default profile)
for wdir in "$SCRIPT_DIR/.config/omniwm/shell/widgets/"*; do
    [[ -d "$wdir" ]] || continue
    wname="$(basename "$wdir")"
    copy_dir_files "$wdir" "$HOME/.config/omniwm/shell/default/widgets/$wname"
done

# Vivaldi windowed-fullscreen extension
link_item "$SCRIPT_DIR/.config/vivaldi-windowed-fs" "$HOME/.config/vivaldi-windowed-fs"

# Ghostty (macOS native Application Support path)
link_item "$SCRIPT_DIR/.config/ghostty/config.ghostty" "$HOME/Library/Application Support/com.mitchellh.ghostty/config.ghostty"

# mpv
link_item "$SCRIPT_DIR/.config/mpv/mpv.conf"   "$HOME/.config/mpv/mpv.conf"
link_item "$SCRIPT_DIR/.config/mpv/input.conf" "$HOME/.config/mpv/input.conf"

# Yazi configs & plugins
for f in init.lua keymap.toml package.toml theme.toml yazi.toml; do
    link_item "$SCRIPT_DIR/.config/yazi/$f" "$HOME/.config/yazi/$f"
done
for pdir in "$SCRIPT_DIR/.config/yazi/plugins/"*; do
    [[ -d "$pdir" ]] || continue
    pname="$(basename "$pdir")"
    link_item "$pdir" "$HOME/.config/yazi/plugins/$pname"
done

# Shell & tmux
link_item "$SCRIPT_DIR/.tmux.conf" "$HOME/.tmux.conf"
link_item "$SCRIPT_DIR/.zshrc"     "$HOME/.zshrc"

# CLI scripts in ~/.local/bin
mkdir -p "$HOME/.local/bin"
for script in omniwm-mode vim-tmux-i3-integration mpv-ilog mpv-slog3; do
    chmod +x "$SCRIPT_DIR/.local/bin/$script"
    link_item "$SCRIPT_DIR/.local/bin/$script" "$HOME/.local/bin/$script"
done

# Karabiner-Elements: copy (not symlink) so Karabiner GUI atomic saves never break links
copy_if_changed "$SCRIPT_DIR/.config/karabiner/karabiner.json" "$HOME/.config/karabiner/karabiner.json" 600

# ------------------------------------------------------------------------------
# 3. Compile Swift helper binaries
# ------------------------------------------------------------------------------
log "3. Compiling Swift helper binaries into ~/.local/bin"

compile_swift() {
    local src="$1"
    local out="$2"
    shift 2
    local tmp="${out}.tmp.$$"
    swiftc -O "$@" "$src" -o "$tmp"
    mv -f "$tmp" "$out"
    chmod +x "$out"
    ok "Compiled $(basename "$out")"
}

# Remove retired desktop-blackout binary if present (replaced by native solid black wallpaper + CreateDesktop=false)
rm -f "$HOME/.local/bin/desktop-blackout"

compile_swift "$SCRIPT_DIR/.local/bin/peek-status.swift"        "$HOME/.local/bin/peek-status"        -framework AppKit -framework IOKit
compile_swift "$SCRIPT_DIR/.local/bin/trackpad-mru-swipe.swift" "$HOME/.local/bin/trackpad-mru-swipe" -framework IOKit
compile_swift "$SCRIPT_DIR/.local/bin/vivaldi-fs-host.swift"    "$HOME/.local/bin/vivaldi-fs-host"
compile_swift "$SCRIPT_DIR/.local/bin/vivaldi-ui-worker.swift"  "$HOME/.local/bin/vivaldi-ui-worker"  -framework AppKit -framework ApplicationServices -framework IOKit

# ------------------------------------------------------------------------------
# 4. Install & enable Login LaunchAgent
# ------------------------------------------------------------------------------
log "4. Installing LaunchAgent (com.andy.omniwm-autostart)"

PLIST_LABEL="com.andy.omniwm-autostart"
PLIST_SRC="$SCRIPT_DIR/Library/LaunchAgents/${PLIST_LABEL}.plist"
PLIST_DST="$HOME/Library/LaunchAgents/${PLIST_LABEL}.plist"
mkdir -p "$HOME/Library/LaunchAgents"
sed "s|/Users/andy|${HOME}|g" "$PLIST_SRC" > "$PLIST_DST"
chmod 644 "$PLIST_DST"

UID_NUM="$(id -u)"
launchctl bootout "gui/${UID_NUM}/${PLIST_LABEL}" >/dev/null 2>&1 || true
launchctl bootstrap "gui/${UID_NUM}" "$PLIST_DST" >/dev/null 2>&1 || true
launchctl enable "gui/${UID_NUM}/${PLIST_LABEL}" >/dev/null 2>&1 || true
ok "Installed & enabled $PLIST_DST"

# ------------------------------------------------------------------------------
# 5. Apply macOS system & app defaults
# ------------------------------------------------------------------------------
log "5. Applying macOS defaults"

defaults write com.apple.dock autohide -bool true
defaults write com.apple.dock showAppExposeGestureEnabled -bool false
defaults write com.apple.spaces spans-displays -bool false
defaults write NSGlobalDomain _HIHideMenuBar -bool true
defaults write NSGlobalDomain AppleAccentColor -int -1
defaults write NSGlobalDomain AppleAquaColorVariant -int 6
defaults write com.adobe.LightroomClassicCC7 NSRequiresAquaSystemAppearance -bool NO

# Solid pure-black wallpaper (shared across desktop & lock screen) + hide Finder desktop icons (0 MB RAM)
prev_cd="$(defaults read com.apple.finder CreateDesktop 2>/dev/null || echo "")"
defaults write com.apple.finder CreateDesktop -bool false
if [[ "$prev_cd" != "0" && "$prev_cd" != "false" ]]; then
    killall Finder >/dev/null 2>&1 || true
fi
BLACK_WALLPAPER="/System/Library/Desktop Pictures/Solid Colors/Black.png"
if [[ -f "$BLACK_WALLPAPER" ]]; then
    osascript -e "tell application \"System Events\" to tell every desktop to set picture to \"${BLACK_WALLPAPER}\"" >/dev/null 2>&1 || true
fi

osascript -e 'tell application "System Events" to set autohide of dock preferences to true' >/dev/null 2>&1 || true
osascript -e 'tell application "System Events" to set autohide menu bar of dock preferences to true' >/dev/null 2>&1 || true
ok "Applied Dock, Menu Bar, solid black wallpaper, Graphite accent, Spaces & Lightroom defaults"

# ------------------------------------------------------------------------------
# 6. Optional private-dotfiles companion restore
# ------------------------------------------------------------------------------
log "6. Checking companion private-dotfiles ($PRIVATE_MACOS_DIR)"

if [[ -d "$PRIVATE_MACOS_DIR" ]]; then
    if [[ -f "$PRIVATE_MACOS_DIR/home/.config/yazi/bookmark" ]]; then
        link_item "$PRIVATE_MACOS_DIR/home/.config/yazi/bookmark" "$HOME/.config/yazi/bookmark"
    fi
    NM_SRC="$PRIVATE_MACOS_DIR/Library/Application Support/Vivaldi/NativeMessagingHosts/com.andy.vivaldi_fs.json"
    NM_DST="$HOME/Library/Application Support/Vivaldi/NativeMessagingHosts/com.andy.vivaldi_fs.json"
    if [[ -f "$NM_SRC" ]]; then
        mkdir -p "$(dirname "$NM_DST")"
        sed "s|/Users/andy|${HOME}|g" "$NM_SRC" > "$NM_DST"
        chmod 644 "$NM_DST"
        ok "Installed Vivaldi Native Messaging host manifest"
    fi
else
    warn "Companion repo not found at $PRIVATE_MACOS_DIR (skipped Yazi bookmarks & Vivaldi Native Messaging manifest)"
fi

# ------------------------------------------------------------------------------
# 7. Start / restart OmniWM session & verify
# ------------------------------------------------------------------------------
if [[ "$SKIP_START" == "0" ]]; then
    log "7. Starting OmniWM session"
    "$HOME/.local/bin/omniwm-mode" restart
    sleep 1.2
    if command -v omniwmctl >/dev/null 2>&1 && omniwmctl ping >/dev/null 2>&1; then
        problems="$(omniwmctl query shell-widgets --json | jq -r '.result.payload.problems | length' 2>/dev/null || echo "?")"
        failed="$(omniwmctl query shell-widgets --json | jq -r '[.result.payload.widgets[] | select(.state != "loaded")] | length' 2>/dev/null || echo "?")"
        ok "OmniShell widgets check: problems=${problems}, non-loaded=${failed}"
    fi
    if [[ -x "$HOME/.local/bin/vivaldi-fs-host" ]]; then
        vstat="$("$HOME/.local/bin/vivaldi-fs-host" --status 2>/dev/null || echo "unreachable")"
        ok "AX worker status: ${vstat}"
    fi
else
    log "7. Skipped session start (--skip-start)"
fi

cat <<'EOF'

==> Provision complete! One-time manual macOS checks (fresh machine only):
  1. System Settings -> Privacy & Security -> Accessibility:
     Grant access to OmniWM.app & Karabiner-Elements.
  2. System Settings -> Privacy & Security -> Full Disk Access:
     Grant access to OmniWM.app (required to read macOS Notifications in dashboard).
  3. Vivaldi -> vivaldi://extensions -> Enable Developer Mode -> Load unpacked:
     Select ~/.config/vivaldi-windowed-fs (if Extension ID changes, update
     ~/Library/Application Support/Vivaldi/NativeMessagingHosts/com.andy.vivaldi_fs.json).
  4. Reboot or log out/in once if Graphite accent / Spaces setting did not take effect immediately.
EOF
