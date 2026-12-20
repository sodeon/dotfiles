#!/usr/bin/bash -ue
cd "$(dirname "$(realpath "$0")")"
. ./backup-restore-config-spec.sh

backup-p() {
    if [ -d "$1" ]; then
        local src_dir=$1
        local dst_dir
        dst_dir=$(echo "$src_dir" | sed 's/^\/home\/[a-zA-Z0-9_]*\/\?\(.*\)/\1/' | sed 's/^\///')
        mkdir -p "$dst_dir"
        cp -a "$src_dir"/. "$dst_dir"/
    elif [ -f "$1" ]; then
        local src_dir dst_dir file
        src_dir=$(dirname "$1")
        dst_dir=$(echo "$src_dir" | sed 's/^\/home\/[a-zA-Z0-9_]*\/\?\(.*\)/.\/\1/' | sed 's/^\///')
        file=$(basename "$1")
        mkdir -p "$dst_dir"
        cp -p "$src_dir/$file" "$dst_dir/"
    fi
}

for item in "${wipe_then_backup_list[@]}"; do
    rm -rf "$item"
    backup-p "$HOME/$item"
done

for item in "${backup_list[@]}"; do
    backup-p "$HOME/$item"
done

if [[ -n ${1-} ]]; then
    for item in "${machine_suffix_backup_list[@]}"; do
        if [ -d "$HOME/$item" ] || [ -f "$HOME/$item" ]; then
            cp -a "$HOME/$item" "$item.$1"
        fi
    done
fi

# keyd systemd config
[ -f /etc/systemd/system/keyd.service ] && cp /etc/systemd/system/keyd.* apps/keyboard-config/keyd/systemd/

# VSCode extensions
command -v code >/dev/null && code --list-extensions > vscode-extensions.list || true

# Discard trivial changes & private scripts (tracked in private-dotfiles)
rm -f .local/share/applications/wine-extension-*
rm -f .local/share/applications/mimeinfo.cache
rm -f bin/jav_rename.sh bin/*/jav_rename.sh
rm -rf bin/hypr/__pycache__ .config/fcitx5/conf/cached_layouts .config/gtk-3.0/bookmarks
