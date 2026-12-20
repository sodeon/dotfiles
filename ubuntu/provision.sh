#!/bin/bash -ue
# Ubuntu 26.04 LTS (Resolute) + Hyprland 0.53 single-track provisioning script
# Idempotent and chroot-safe.
cd "$(dirname "$(realpath "$0")")"

#------------------------------------------------------------------------------
# Helpers
#------------------------------------------------------------------------------
tmp=/tmp/provision
IN_CHROOT=0
if sudo systemd-detect-virt -r >/dev/null 2>&1; then
    IN_CHROOT=1
fi

apt-force() {
    sudo DEBIAN_FRONTEND=noninteractive apt-get --assume-yes "$@"
}

cd-temp() {
    pushd "$tmp" >/dev/null
}

cd-before-temp() {
    while popd >/dev/null 2>&1; do
        :
    done
}

rm -rf "$tmp"
mkdir -p "$tmp"


#------------------------------------------------------------------------------
# Software installation (Ubuntu 26.04 LTS native apt)
#------------------------------------------------------------------------------
apt-force update
apt-force upgrade

# Core CLI & development tools
apt-force install \
    git gh python3-pip pipx python-is-python3 tealdeer vim-gtk3 \
    zsh tmux fd-find highlight dos2unix ripgrep fzf bc \
    htop iftop iotop nmon sysstat btop \
    ranger libimage-exiftool-perl mediainfo docx2txt odt2txt ffmpegthumbnailer ffmpeg \
    poppler-utils resvg zoxide \
    imagemagick ncdu moreutils tree \
    curl wget openssh-client traceroute mtr netcat-openbsd \
    bsdmainutils fastfetch \
    cmatrix cowsay fortune-mod toilet figlet lolcat \
    linux-tools-generic linux-tools-common \
    cmake make build-essential autotools-dev gdb gcc g++ \
    debian-goodies sshfs evtest hardinfo2 gparted smartmontools \
    ddcutil lm-sensors unrar 7zip \
    adb go-mtpfs mtp-tools gphotofs gphoto2 cifs-utils \
    wakeonlan ethtool jq socat

# Desktop foundation, Audio (PipeWire + BT), NTFS, Polkit, AppImage FUSE
apt-force install \
    pipewire pipewire-pulse pipewire-alsa pipewire-jack wireplumber \
    libspa-0.2-bluetooth gstreamer1.0-pipewire bluez \
    pulseaudio-utils pavucontrol \
    ntfs-3g polkitd hyprpolkitagent dbus-user-session upower \
    xdg-utils libnotify-bin x11-xserver-utils libfuse2t64 \
    mesa-vulkan-drivers vulkan-tools

# Hyprland & native Wayland desktop toolchain
apt-force install \
    hyprland xdg-desktop-portal xdg-desktop-portal-hyprland xdg-desktop-portal-gtk \
    hypridle hyprlock hyprpicker waybar foot swayimg python3-cairo libgtk-layer-shell0 imv grim slurp wl-clipboard \
    libayatana-appindicator3-1 \
    wf-recorder ydotool rofi rofi-dev rofimoji qalc libqalculate-dev libtool meson ninja-build \
    dunst nwg-look qt6ct

# Fonts & Input Method (Ubuntu UI font, Noto CJK TC/JP, FiraCode, fcitx5 + Boshiamy)
apt-force install \
    fonts-ubuntu fonts-noto-cjk fonts-firacode fonts-font-awesome fonts-noto-color-emoji \
    fcitx5 fcitx5-chinese-addons fcitx5-table-boshiamy fcitx5-config-qt fcitx5-frontend-all

# Desktop apps
apt-force install \
    qbittorrent cmus mpv zathura libreoffice

# Keyboard/mouse remapping daemon (evdev/uinput)
apt-force install keyd

# Remove unattended-upgrades
apt-force purge unattended-upgrades || true
apt-force autoremove


#------------------------------------------------------------------------------
# Shell / Vim / Tmux plugin managers (idempotent)
#------------------------------------------------------------------------------
if [ ! -d "$HOME/.oh-my-zsh" ]; then
    RUNZSH=no CHSH=no sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended --keep-zshrc
fi
mkdir -p "$HOME/.oh-my-zsh/plugins" "${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/plugins"
cp -rf .oh-my-zsh/plugins/sd "$HOME/.oh-my-zsh/plugins/"

if [ ! -d "${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/plugins/zsh-syntax-highlighting" ]; then
    cd-temp
    git clone --depth=1 https://github.com/zsh-users/zsh-syntax-highlighting.git
    cp -rf zsh-syntax-highlighting "${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/plugins/zsh-syntax-highlighting"
    chmod 755 "${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/plugins/zsh-syntax-highlighting"
    cd-before-temp
fi

if [ ! -f "$HOME/.vim/autoload/plug.vim" ]; then
    curl -fLo "$HOME/.vim/autoload/plug.vim" --create-dirs https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim
fi

if [ ! -d "$HOME/.tmux/plugins/tpm" ]; then
    mkdir -p "$HOME/.tmux/plugins"
    git clone --depth=1 https://github.com/tmux-plugins/tpm "$HOME/.tmux/plugins/tpm"
fi

# Set zsh as default shell
sudo chsh -s "$(which zsh)" "$USER" || true

# Build TLDR cache (best-effort)
tldr -u || true

# Bash argument parsing library
sudo dpkg -i ./apps/bash-argsparse_1.8_all.deb || apt-force -f install


#------------------------------------------------------------------------------
# Ubuntu 26.04 `imv` installs /usr/bin/imv-wayland (no `imv` symlink); expose `imv` on PATH
if [ -x /usr/bin/imv-wayland ]; then
    sudo ln -sf /usr/bin/imv-wayland /usr/local/bin/imv
fi

# Build rofi-calc plugin against Ubuntu 26.04 rofi 2.0 (enables Super tap cycling combi <-> calc)
if [ ! -f /usr/lib/x86_64-linux-gnu/rofi/libcalc.so ] && [ ! -f /usr/lib/x86_64-linux-gnu/rofi/calc.so ]; then
    cd-temp
    git clone --depth=1 https://github.com/svenstaro/rofi-calc.git
    cd rofi-calc
    meson setup build --prefix=/usr
    ninja -C build
    sudo ninja -C build install
    cd-before-temp
fi

# Yazi file manager (official Linux x86_64 release -> ~/.local/bin)
if [ ! -x "$HOME/.local/bin/yazi" ] && ! command -v yazi >/dev/null 2>&1; then
    cd-temp
    yazi_zip="yazi-x86_64-unknown-linux-gnu.zip"
    curl -fLo "$yazi_zip" "https://github.com/sxyazi/yazi/releases/latest/download/$yazi_zip"
    7z x -y "$yazi_zip" >/dev/null
    mkdir -p "$HOME/.local/bin"
    install -m 0755 yazi-x86_64-unknown-linux-gnu/{yazi,ya} "$HOME/.local/bin/"
    cd-before-temp
fi

# Restore dotfiles & post-installation config
#------------------------------------------------------------------------------
chmod +x ./restore.sh
./restore.sh "${DOTFILES_MACHINE:-desktop}"

# Install Yazi third-party plugins declared in ~/.config/yazi/package.toml
if [ -x "$HOME/.local/bin/ya" ] && [ -f "$HOME/.config/yazi/package.toml" ]; then
    "$HOME/.local/bin/ya" pkg install || true
fi

git config --global credential.helper 'cache --timeout=7200'
git config --global diff.tool vimdiff

xdg-mime default ranger.desktop inode/directory || true
xdg-mime default swayimg.desktop image/png image/jpeg image/gif image/webp image/bmp image/tiff image/avif image/heif || true
gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark' 2>/dev/null || true
gsettings set org.gnome.desktop.interface gtk-theme 'Adwaita-dark' 2>/dev/null || true

# Disable Ubuntu crash/error reporting
sudo systemctl mask apport apport-autoreport whoopsie whoopsie.path kerneloops 2>/dev/null || true

# Additional fonts (skip if already present in shared ~/.fonts)
if [ ! -d "$HOME/.fonts" ] || [ -z "$(ls -A "$HOME/.fonts" 2>/dev/null)" ]; then
    cd-temp
    git clone --depth=1 https://github.com/Znuff/consolas-powerline.git
    mkdir -p "$HOME/.fonts"
    cp -rf ./consolas-powerline/*.ttf "$HOME/.fonts/"
    cd-before-temp
fi
fc-cache -f || true

# Hardware group memberships (DDC backlight, disks, uinput/ydotool)
sudo usermod -a -G video,i2c,disk,input "$USER"
echo 'KERNEL=="uinput", GROUP="input", MODE="0660", OPTIONS+="static_node=uinput"' \
    | sudo tee /etc/udev/rules.d/99-uinput.rules >/dev/null

# Increase inotify limits for IDE / language servers / file managers
sudo tee /etc/sysctl.d/99-desktop.conf >/dev/null <<'EOF'
fs.inotify.max_user_watches = 524288
fs.inotify.max_user_instances = 1024
EOF
if [ "$IN_CHROOT" -eq 0 ]; then
    sudo sysctl --system >/dev/null || true
fi

# Allow FUSE / sshfs mounts under /net (used by ~/bin/wake-mount)
if [ -f /etc/apparmor.d/fusermount3 ]; then
    sudo install -d -m 0755 /etc/apparmor.d/local
    sudo tee /etc/apparmor.d/local/fusermount3 >/dev/null <<'EOF'
# Allow sshfs / FUSE mounts under /net (used by ~/bin/wake-mount)
mount fstype=@{fuse_types} options=(nosuid,nodev) options in (ro,rw,noatime,dirsync,nodiratime,noexec,sync) -> /net/**/,
umount /net/**/,
EOF
    sudo chmod 0644 /etc/apparmor.d/local/fusermount3
    if [ "$IN_CHROOT" -eq 0 ] && command -v apparmor_parser >/dev/null 2>&1; then
        sudo apparmor_parser -r /etc/apparmor.d/fusermount3 || true
    fi
fi

# Keyboard/mouse keyd setup
./apps/keyboard-config/install.sh
sudo systemctl enable keyd.service
if [ "$IN_CHROOT" -eq 0 ]; then
    sudo systemctl restart keyd.service || true
fi

# Ubuntu 26.04's ydotool package provides /usr/lib/systemd/user/ydotool.service
mkdir -p "$HOME/.config/systemd/user/default.target.wants"
if [ -f /usr/lib/systemd/user/ydotool.service ]; then
    ln -sf /usr/lib/systemd/user/ydotool.service "$HOME/.config/systemd/user/default.target.wants/ydotool.service"
fi


#------------------------------------------------------------------------------
# Clean up
#------------------------------------------------------------------------------
rm -rf "$tmp"

figlet "Success" || echo "=== Success ==="
echo "* Reboot system for new settings to take effect."
