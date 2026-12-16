#!/bin/bash -ue
cd "$(dirname "$(realpath "$0")")"

sudo cp keyd/systemd/* /etc/systemd/system/
sudo cp keyd/helpers/* /usr/local/bin/

mkdir -p "$HOME/.config/keyd" "$HOME/bin"
cp -a ../../.config/keyd/. "$HOME/.config/keyd/"
cp -f ../../bin/activate-hotkeys "$HOME/bin/activate-hotkeys"

sudo rm -rf /etc/keyd                       && sudo ln -s "$HOME/.config/keyd"         /etc/keyd
sudo rm -rf /usr/local/bin/activate-hotkeys && sudo ln -s "$HOME/bin/activate-hotkeys" /usr/local/bin/activate-hotkeys

# Ubuntu 26.04 apt `keyd` installs the binary as /usr/bin/keyd.rvaiya to avoid clash with `onak`.
# Symlink it to /usr/local/bin/keyd so `keyd` CLI, activate-hotkeys, and keyd.service work uniformly.
if [ -x /usr/bin/keyd.rvaiya ]; then
    sudo ln -sf /usr/bin/keyd.rvaiya /usr/local/bin/keyd
fi
# If mouse matching (`m:`) exhibits regressions on 2.5.0, uncomment the fallback below:
# sudo cp keyd.2.4.2 /usr/local/bin/keyd

sudo groupadd -f keyd
sudo usermod -a -G keyd "$USER"
