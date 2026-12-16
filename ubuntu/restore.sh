#!/bin/bash -ue
cd "$(dirname "$(realpath "$0")")"
. ./backup-restore-config-spec.sh

restore-p() {
    if [ -d "$1" ]; then
        local src_dir=$1
        local dst_dir=$HOME/$1
        mkdir -p "$dst_dir"
        cp -a "$src_dir"/. "$dst_dir"/
    elif [ -f "$1" ]; then
        local src_dir
        src_dir=$(dirname "./$1")
        local dst_dir="$HOME/$src_dir"
        local file
        file=$(basename "$1")
        mkdir -p "$dst_dir"
        cp -p "$src_dir/$file" "$dst_dir/"
    fi
}

for item in "${wipe_then_backup_list[@]}"; do
    rm -rf "$HOME/$item"
    restore-p "$item"
done

for item in "${backup_list[@]}"; do
    restore-p "$item"
done

if [[ -n ${1-} ]]; then
    for item in "${machine_suffix_backup_list[@]}"; do
        [ -f "$item.$1" ] && mkdir -p "$(dirname "$HOME/$item")" && cp -a "$item.$1" "$HOME/$item"
        [ -d "$item.$1" ] && mkdir -p "$HOME/$item" && cp -a "$item.$1"/. "$HOME/$item"/
    done
fi

# Ensure hypr helper scripts and executable bits are intact
chmod +x "$HOME/bin/hypr/"* "$HOME/bin/window-management/"* "$HOME/.local/lib/bash/"* 2>/dev/null || true
