#!/bin/bash
#------------------------------------------------------------------------------
# macOS shell aliases (compatible with both bash and zsh)
#------------------------------------------------------------------------------
# Let alias still work after sudo (paired with oh-my-zsh `sd` plugin)
alias sd='sudo '

alias lr='ls -rtla'

# Most used programs
alias p='ping'
alias o='open'
alias t='touch'
alias v='vim'
alias d='diff'
alias d.='vimdiff'
alias rgf='rg --fixed-strings'
tabnew() { vim --remote-tab "$@"; fg; } # Used with ":Serve" in vim

# Output manipulation
body() { IFS= read -r header; printf '%s\n' "$header"; "$@"; }

# File discovery (Homebrew fd)
alias fd='command fd --hidden --full-path --exclude .git --type d'
alias ff='command fd --hidden --full-path --exclude .git --type f'

# Process management
alias ap='ps aux'
alias jo='jobs'

# Git
alias g='git'

alias fetch='fastfetch'

#------------------------------------------------------------------------------
# Utilities
#------------------------------------------------------------------------------
alias escape-space='sed '"'"'s/ /\\ /g'"'"
dirdiff() { vim -c "DirDiff $*"; }

alias ytdl="yt-dlp --remote-components ejs:github"
alias ytdla="yt-dlp -x --audio-format=wav"
ytdls() {
    if [[ $# -le 1 ]]; then
        yt-dlp --list-subs "$1" | sed -e '1,/^Language/ d'
    else
        yt-dlp --skip-download --write-sub --sub-lang "$2" "$1"
    fi
}

alias rsync.="rsync -a --progress"
alias rsync-win="rsync -rlu --progress"

memory() {
    ps aux | awk '{print $6/1024 " MB\t\t" $11}' | sort -n
}

alias du.='ncdu --exclude /Volumes --exclude /System/Volumes'
alias df.="df -h | grep -e '^Filesystem' -e '/dev/disk' --color=never | grep -e '^Filesystem' -e 'Gi' -e 'Ti' | body sort"

# Change shell CWD to Yazi's exit directory
function y() {
    local tmp="$(mktemp -t "yazi-cwd.XXXXXX")" cwd
    yazi "$@" --cwd-file="$tmp"
    if cwd="$(command cat -- "$tmp")" && [ -n "$cwd" ] && [ "$cwd" != "$PWD" ]; then
        builtin cd -- "$cwd"
    fi
    rm -f -- "$tmp"
}
