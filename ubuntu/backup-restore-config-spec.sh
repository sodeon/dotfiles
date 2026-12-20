#!/bin/bash
# Config spec for backup.sh and restore.sh (Ubuntu 26.04 LTS + Hyprland single-track)

wipe_then_backup_list=(
    bin
    .local/lib/bash
)

backup_list=(
    .bash_aliases
    .tmux.conf
    .vimrc
    .gvimrc
    .zshrc
    .zprofile
    .profile
    .Xresources
    .lesskey

    .local/share/applications
    .oh-my-zsh/{themes/andy.zsh-theme,plugins/sd/sd.plugin.zsh}

    .config/environment.d
    .config/vivaldi-css-mod
    .config/keyd
    .config/hypr
    .config/waybar
    .config/foot
    .config/fontconfig
    .config/gtk-3.0
    .config/gtk-4.0
    .config/swayimg
    .config/imv
    .config/fcitx5
    .config/htop
    .config/dunst
    .config/rofi
    .config/ranger
    .config/yazi/{init.lua,keymap.toml,theme.toml,yazi.toml,package.toml}
    .config/yazi/plugins/{raw-preview.yazi,video-spot.yazi,ranger-toggles.yazi,folder-size.yazi}
    .config/zathura
    .config/mpv/{scripts,shaders,luts}
    .config/mcomix
    .config/systemd/user
    .config/hardware

    .config/mpv/input.conf
    .config/cmus/rc
    .config/Code/User/{settings.json,keybindings.json}
    .config/MangoHud/MangoHud.conf

    # examples
    .config/autohotkeyrc.example
    .config/dotfiles/dotfilesrc.example
)

# Files and directories to backup with machine name as file name suffix.
machine_suffix_backup_list=(
    .config/profile_vars
    .config/autohotkeyrc
    .config/record-screen.rc
    .config/mpv/mpv.conf
    .config/dotfiles/dotfilesrc
)
