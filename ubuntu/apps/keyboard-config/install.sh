#!/bin/bash -ue
cd "$(dirname "$(realpath "$0")")"

sudo cp keyd/systemd/* /etc/systemd/system/
sudo cp keyd/helpers/* /usr/local/bin/

mkdir -p "$HOME/.config/keyd" "$HOME/bin"
cp -a ../../.config/keyd/. "$HOME/.config/keyd/"
cp -f ../../bin/activate-hotkeys "$HOME/bin/activate-hotkeys"

sudo rm -rf /etc/keyd                       && sudo ln -s "$HOME/.config/keyd"         /etc/keyd
sudo rm -rf /usr/local/bin/activate-hotkeys && sudo ln -s "$HOME/bin/activate-hotkeys" /usr/local/bin/activate-hotkeys

# Pin to keyd 2.4.2: keyd 2.5.0 changed mouse1/mouse2 vs mouseback/mouseforward and regresses
# mouse layer matching (s1/s2/hyperscroll). Remove any existing symlink first so we never clobber /usr/bin/keyd.rvaiya.
sudo rm -f /usr/local/bin/keyd
sudo cp keyd.2.4.2 /usr/local/bin/keyd
sudo chmod 755 /usr/local/bin/keyd

sudo groupadd -f keyd
sudo usermod -a -G keyd "$USER"
