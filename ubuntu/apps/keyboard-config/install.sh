#!/bin/bash -ue
cd "$(dirname "$(realpath "$0")")"

sudo cp keyd/systemd/* /etc/systemd/system/
sudo cp keyd/helpers/* /usr/local/bin/

mkdir -p "$HOME/.config/keyd" "$HOME/bin"
cp -a ../../.config/keyd/. "$HOME/.config/keyd/"
cp -f ../../bin/activate-hotkeys "$HOME/bin/activate-hotkeys"

sudo rm -rf /etc/keyd                       && sudo ln -s "$HOME/.config/keyd"         /etc/keyd
sudo rm -rf /usr/local/bin/activate-hotkeys && sudo ln -s "$HOME/bin/activate-hotkeys" /usr/local/bin/activate-hotkeys

# Use custom-patched keyd.2.4.2 (b187041-dirty): it patches DEV_MOUSE_SCROLL (REL_WHEEL)
# to inject KEY_F13/KEY_F14 into kbd_process_events so mouse scroll layers (s1/s2/alt/hyperscroll)
# work on any mouse. Stock apt keyd 2.5.0 passes scroll directly to vkbd_mouse_scroll instead.
# Remove any existing symlink first so we never clobber /usr/bin/keyd.rvaiya.
sudo rm -f /usr/local/bin/keyd
sudo cp keyd.2.4.2 /usr/local/bin/keyd
sudo chmod 755 /usr/local/bin/keyd

sudo groupadd -f keyd
sudo usermod -a -G keyd "$USER"
