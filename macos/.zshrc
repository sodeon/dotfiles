echo $PATH | grep -q "$HOME/.local/lib/bash" || export PATH=$HOME/.local/lib/bash:$PATH
echo $PATH | grep -q "$HOME/bin"             || export PATH=$HOME/bin:$PATH
export ZSH="$HOME/.oh-my-zsh"

# Theme
if [ ! -z $SSH_CONNECTION ] && [ -f $ZSH/themes/andy-mod.zsh-theme ]; then
    ZSH_THEME="andy-mod" ||
elif [ -f $ZSH/themes/andy.zsh-theme     ]; then
    ZSH_THEME="andy"
else
    ZSH_THEME="robbyrussell" # Default. Could also set "random"
fi

# Uncomment the following line to use case-sensitive completion.
# CASE_SENSITIVE="true"

# Completion switch
# CASE_SENSITIVE="true"
HYPHEN_INSENSITIVE="true"

# oh-my-zsh auto-update
DISABLE_AUTO_UPDATE="true"
# export UPDATE_ZSH_DAYS=13

# Disable auto-setting terminal title.
# DISABLE_AUTO_TITLE="true"

# Command auto-correction.
ENABLE_CORRECTION="true"

# Display red dots whilst waiting for completion.
# COMPLETION_WAITING_DOTS="true"

# If you want to disable marking untracked files under VCS as dirty. This makes repository status check for large repositories much, much faster.
# DISABLE_UNTRACKED_FILES_DIRTY="true"

# If you want to change the command execution time stamp shown in the history command output. The optional three formats: "mm/dd/yyyy"|"dd.mm.yyyy"|"yyyy-mm-dd"
# HIST_STAMPS="mm/dd/yyyy"

# 10x increase .zsh_history size (default: 10000 lines)
export HISTSIZE=100000
export SAVEHIST=$HISTSIZE
setopt EXTENDED_HISTORY


#--------------------------------------------------------------------------------------------------------------
# Pre-oh-my-zsh settings
#--------------------------------------------------------------------------------------------------------------
# Add pip executables (used by AWS)
export PATH=~/.local/bin:$PATH

# Defualt programs
export EDITOR='/usr/bin/vim'
export VIEWER='/usr/bin/vim'
# export PAGER='/usr/bin/less'

unsetopt beep # Disable tab not found sound

# Overwrite cursor style so that vim cursor settings won't bleed to other tmux panes/windows
# 6: line, no blinking.  5: line, blinking.  2: block, no blinking. 1: block, blinking
echo -ne "\e[6 q"

# stty -ixon # Disable c-s that freeze the terminal (it's a Linux behavior)

setopt +o nomatch # Avoid "'no match found' error when running find with * as part of pattern"

# bold, yellow
# export GREP_COLOR='mt=1;33'


#--------------------------------------------------------------------------------------------------------------
# oh-my-Zsh
#--------------------------------------------------------------------------------------------------------------
plugins=(
  fancy-ctrl-z

  # Enable smart history search when for vi mode binding
  # history-substring-search

  # File system
  pj
  jump

  # Typing assist
  # zsh-syntax-highlighting
  colored-man-pages
  #compleat # hasn't tried, seems zsh already has such functions
  #zsh-autosuggestions
  #zsh-completions # there really isn't anything helpful (in ~/.oh-my-zsh/custom/plugins/zsh-completions/src)

  # Command helpers
  # NOTE: When adding new helper, remember to re-run $compinit and check ~/.zcompdump to see if the changes applied
  # sudo
  sd # sd uses sd to replace sudo. sd allows alias to be recognized using sudo
  #docker
  #pip
  git
)
source $ZSH/oh-my-zsh.sh


#--------------------------------------------------------------------------------------------------------------
# Post oh-my-zsh settings
#--------------------------------------------------------------------------------------------------------------
PROJECT_PATHS=($HOME/code)


#--------------------------------------------------------------------------------------------------------------
# Aliases
#--------------------------------------------------------------------------------------------------------------
source ~/.bash_aliases

# zsh only aliases
alias j='jump'


#--------------------------------------------------------------------------------------------------------------
# Key bindings
#--------------------------------------------------------------------------------------------------------------
# Vim navigation keys in menu completion
zstyle ':completion:*' menu select
zmodload zsh/complist
bindkey -M menuselect 'h' vi-backward-char
bindkey -M menuselect 'k' vi-up-line-or-history
bindkey -M menuselect 'l' vi-forward-char
bindkey -M menuselect 'j' vi-down-line-or-history

autoload -Uz copy-earlier-word
zle -N copy-earlier-word
bindkey '\e.' insert-last-word
bindkey '\e,' copy-earlier-word


#--------------------------------------------------------------------------------------------------------------
# External tools
#--------------------------------------------------------------------------------------------------------------
# Added by Antigravity CLI installer
export PATH="$HOME/.local/bin:$PATH"

# OmniWM: let Alt+h/j/k/l (sent by Left Cmd + h/j/k/l in Ghostty) cross into OmniWM from bare zsh
if [[ -o interactive ]]; then
    _omniwm_focus() {
        if [[ -x "$HOME/.local/bin/vim-tmux-i3-integration" ]]; then
            "$HOME/.local/bin/vim-tmux-i3-integration" focus "$1" >/dev/null 2>&1
        else
            local sock="${OMNIWM_SOCKET:-$HOME/Library/Application Support/com.barut.OmniWM/ipc.sock}"
            [[ -S "$sock" ]] && /opt/homebrew/bin/omniwmctl command focus "$1" >/dev/null 2>&1
        fi
    }
    _omniwm_focus_l() { _omniwm_focus left; };  zle -N _omniwm_focus_l; bindkey '\eh' _omniwm_focus_l
    _omniwm_focus_j() { _omniwm_focus down; };  zle -N _omniwm_focus_j; bindkey '\ej' _omniwm_focus_j
    _omniwm_focus_k() { _omniwm_focus up; };    zle -N _omniwm_focus_k; bindkey '\ek' _omniwm_focus_k
    _omniwm_focus_r() { _omniwm_focus right; }; zle -N _omniwm_focus_r; bindkey '\el' _omniwm_focus_r

    # When exiting (exit / Ctrl+D) the last top-level Ghostty on WS 2 (Term), spawn the replacement
    # BEFORE this shell exits so macOS never activates another app / flashes another workspace.
    if [[ -z "${TMUX-}" && "${TERM_PROGRAM-}" == "ghostty" && "${SHLVL:-1}" -eq 1 ]]; then
        _omniwm_term_pre_exit() {
            local sock="${OMNIWM_SOCKET:-$HOME/Library/Application Support/com.barut.OmniWM/ipc.sock}"
            [[ -S "$sock" && -x /opt/homebrew/bin/omniwmctl ]] || return 0
            local row ws counts
            row="$(/opt/homebrew/bin/omniwmctl query workspaces --focused --fields raw-name,window-counts --format tsv 2>/dev/null | tail -n 1)"
            ws="${${(s:	:)row}[2]}"
            counts="${${(s:	:)row}[7]}"
            if [[ "$ws" == "2" && "$counts" == *"total=1,"* ]]; then
                /usr/bin/open -na Ghostty >/dev/null 2>&1
                local i=0
                while (( i < 15 )); do
                    sleep 0.03
                    row="$(/opt/homebrew/bin/omniwmctl query workspaces --workspace 2 --fields raw-name,window-counts --format tsv 2>/dev/null | tail -n 1)"
                    counts="${${(s:	:)row}[7]}"
                    [[ "$counts" != *"total=1,"* && "$counts" != *"total=0,"* ]] && break
                    (( i++ ))
                done
            fi
        }
        autoload -Uz add-zsh-hook
        add-zsh-hook zshexit _omniwm_term_pre_exit
    fi
fi
