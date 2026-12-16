# Ensure zsh login shells (including GDM3 Wayland sessions) load ~/.profile
[ -f "$HOME/.profile" ] && emulate sh -c '. "$HOME/.profile"'
