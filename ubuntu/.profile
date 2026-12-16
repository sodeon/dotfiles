# ~/.profile: executed by the command interpreter for login shells.
if [ -n "$BASH_VERSION" ]; then
    if [ -f "$HOME/.bashrc" ]; then
        . "$HOME/.bashrc"
    fi
fi

if [ -d "$HOME/bin" ]; then
    PATH="$HOME/bin:$PATH"
fi

if [ -d "$HOME/.local/bin" ]; then
    PATH="$HOME/.local/bin:$PATH"
fi

if [ -d "$HOME/.local/lib/bash" ]; then
    PATH="$HOME/.local/lib/bash:$PATH"
fi

[ -f "$HOME/.config/profile_vars" ] && source "$HOME/.config/profile_vars"
[ -f "$HOME/.deno/env" ] && . "$HOME/.deno/env"
