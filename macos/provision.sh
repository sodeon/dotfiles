#!/usr/bin/env bash
set -euo pipefail

# Single-command macOS OmniWM & dotfiles provisioner (idempotent).
# Restores Homebrew packages, copies all public configs via restore.sh, compiles Swift helpers,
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

log()  { printf "\n==> %s\n" "$*"; }
ok()   { printf "  [OK] %s\n" "$*"; }
warn() { printf "  [WARN] %s\n" "$*" >&2; }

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

    FORMULAE=(tmux yazi mpv ffmpeg yt-dlp jq fd ripgrep fzf zoxide switchaudio-osx)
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
# 2. Seed OmniWM default shell libs & restore all public configs (copy-based)
# ------------------------------------------------------------------------------
log "2. Restoring public configs via macos/restore.sh"

OMNI_SHELL_SRC="/Applications/OmniWM.app/Contents/Resources/OmniWM_OmniWM.bundle/Contents/Resources/ShellDefault"
OMNI_SHELL_DST="$HOME/.config/omniwm/shell/default"
if [[ -d "$OMNI_SHELL_SRC" && ! -d "$OMNI_SHELL_DST/lib" ]]; then
    mkdir -p "$OMNI_SHELL_DST"
    cp -R "$OMNI_SHELL_SRC/." "$OMNI_SHELL_DST/"
    ok "Seeded ~/.config/omniwm/shell/default from OmniWM.app"
fi

"$SCRIPT_DIR/restore.sh"
ok "Public configs synced to \$HOME"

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
# 4. Enable Login LaunchAgent (plist already rendered by macos/restore.sh)
# ------------------------------------------------------------------------------
log "4. Enabling LaunchAgent (com.andy.omniwm-autostart)"

PLIST_LABEL="com.andy.omniwm-autostart"
PLIST_DST="$HOME/Library/LaunchAgents/${PLIST_LABEL}.plist"

UID_NUM="$(id -u)"
launchctl bootout "gui/${UID_NUM}/${PLIST_LABEL}" >/dev/null 2>&1 || true
launchctl bootstrap "gui/${UID_NUM}" "$PLIST_DST" >/dev/null 2>&1 || true
launchctl enable "gui/${UID_NUM}/${PLIST_LABEL}" >/dev/null 2>&1 || true
ok "Enabled $PLIST_DST"

# ------------------------------------------------------------------------------
# 5. Apply macOS system & app defaults
# ------------------------------------------------------------------------------
log "5. Applying macOS defaults"

defaults write com.apple.dock autohide -bool true
defaults write com.apple.dock showAppExposeGestureEnabled -bool false
defaults write com.apple.spaces spans-displays -bool false
defaults write com.apple.WindowManager EnableStandardClickToShowDesktop -bool false
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 36 '<dict><key>enabled</key><false/><key>value</key><dict><key>parameters</key><array><integer>65535</integer><integer>103</integer><integer>8388608</integer></array><key>type</key><string>standard</string></dict></dict>'
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 37 '<dict><key>enabled</key><false/><key>value</key><dict><key>parameters</key><array><integer>65535</integer><integer>103</integer><integer>8519680</integer></array><key>type</key><string>standard</string></dict></dict>'
/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u >/dev/null 2>&1 || true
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

# qView (non-RAW image viewer): pitch-black canvas, never fight OmniWM window size, swayimg-aligned shortcuts
defaults write com.qview.qView options.bgcolorenabled -bool true
defaults write com.qview.qView options.bgcolor -string "#000000"
defaults write com.qview.qView options.titlebarmode -int 3
defaults write com.qview.qView options.titlebaralwaysdark -bool true
defaults write com.qview.qView options.windowresizemode -int 0
defaults write com.qview.qView options.quitonlastwindow -bool true
defaults write com.qview.qView options.menubarenabled -bool false
defaults write com.qview.qView options.fullscreendetails -bool false
defaults write com.qview.qView options.preloadingmode -int 2
defaults write com.qview.qView options.loopfoldersenabled -bool true
defaults write com.qview.qView options.scalefactor -int 25
defaults write com.qview.qView options.colorspaceconversion -int 1
defaults write com.qview.qView options.updatenotifications -bool false
defaults write com.qview.qView shortcuts.nextfile -array "C" "N" "Space" "Right" "PgDown"
defaults write com.qview.qView shortcuts.previousfile -array "V" "P" "Left" "PgUp"
defaults write com.qview.qView shortcuts.firstfile -array "G" "Home"
defaults write com.qview.qView shortcuts.lastfile -array "Shift+G" "End"
defaults write com.qview.qView shortcuts.zoomin -array "=" "+" "Ctrl+="
defaults write com.qview.qView shortcuts.zoomout -array "-" "_" "Ctrl+-"
defaults write com.qview.qView shortcuts.resetzoom -array "Z" "W" "Ctrl+0"
defaults write com.qview.qView shortcuts.originalsize -array "0" "Backspace"
defaults write com.qview.qView shortcuts.rotateleft -array "'<'"
defaults write com.qview.qView shortcuts.rotateright -array "'>'"
defaults write com.qview.qView shortcuts.mirror -array "|"
defaults write com.qview.qView shortcuts.flip -array "Shift+F"
defaults write com.qview.qView shortcuts.fullscreen -array "F" "Ctrl+Meta+F"
defaults write com.qview.qView shortcuts.slideshow -array "S"
defaults write com.qview.qView shortcuts.reloadfile -array "R" "Ctrl+R"
defaults write com.qview.qView shortcuts.showfileinfo -array "I"
defaults write com.qview.qView shortcuts.pause -array "Meta+Space"
defaults write com.qview.qView shortcuts.nextframe -array "Meta+N"
defaults write com.qview.qView shortcuts.closewindow -array "Q" "X" "Esc" "Ctrl+W"
defaults write com.qview.qView shortcuts.quit -array "Ctrl+Q"

# Default handlers via duti (Sioyek for PDF, qView for images & camera RAW)
if command -v duti >/dev/null 2>&1; then
    if [[ -d /Applications/sioyek.app ]]; then
        duti -s info.sioyek.sioyek com.adobe.pdf viewer 2>/dev/null || true
        duti -s info.sioyek.sioyek .pdf viewer 2>/dev/null || true
    fi
    if [[ -d /Applications/qView.app ]]; then
        /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/qView.app 2>/dev/null || true
        for uti in public.jpeg public.png public.heic org.webmproject.webp com.compuserve.gif public.tiff com.microsoft.bmp public.avif public.svg-image public.camera-raw-image com.sony.arw-raw-image com.canon.cr2-raw-image com.canon.cr3-raw-image com.nikon.raw-image com.fuji.raw-image com.adobe.raw-image com.olympus.raw-image com.panasonic.rw2-raw-image .jpg .jpeg .png .heic .webp .gif .tif .tiff .bmp .avif .svg .arw .cr2 .cr3 .nef .raf .dng .orf .rw2 .pef .srw; do
            duti -s com.interversehq.qView "$uti" all 2>/dev/null || true
        done
    fi
fi

ok "Applied Dock, Menu Bar, solid black wallpaper, Graphite accent, Spaces, Lightroom, qView & duti defaults"

# ------------------------------------------------------------------------------
# 6. Optional private-dotfiles companion restore
# ------------------------------------------------------------------------------
log "6. Checking companion private-dotfiles ($PRIVATE_MACOS_DIR)"

if [[ -x "$PRIVATE_MACOS_DIR/restore.sh" ]]; then
    "$PRIVATE_MACOS_DIR/restore.sh"
    ok "Private macOS configs restored from $PRIVATE_MACOS_DIR"
else
    warn "Companion repo restore script not found at $PRIVATE_MACOS_DIR/restore.sh (skipped Yazi bookmarks & Vivaldi Native Messaging manifest)"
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
