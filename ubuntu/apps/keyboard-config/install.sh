#!/bin/bash -ue
cd "$(dirname "$(realpath "$0")")"

sudo cp keyd/systemd/* /etc/systemd/system/
sudo cp keyd/helpers/* /usr/local/bin/

mkdir -p "$HOME/.config/keyd" "$HOME/bin"
cp -a ../../.config/keyd/. "$HOME/.config/keyd/"
cp -f ../../bin/activate-hotkeys "$HOME/bin/activate-hotkeys"

sudo rm -rf /etc/keyd                       && sudo ln -s "$HOME/.config/keyd"         /etc/keyd
sudo rm -rf /usr/local/bin/activate-hotkeys && sudo ln -s "$HOME/bin/activate-hotkeys" /usr/local/bin/activate-hotkeys

# Prefer apt-installed keyd (/usr/bin/keyd, v2.5.0 on Ubuntu 26.04).
# If mouse matching (`m:`) exhibits regressions on 2.5.0, uncomment the fallback below:
# sudo cp keyd.2.4.2 /usr/local/bin/keyd

sudo groupadd -f keyd
sudo usermod -a -G keyd "$USER"
