# NOTE: urxvt has limited emoji support. Thus, does not use emoji for error return prompt.

# If command success, no hint

local ret_status="%(?::%{$fg_bold[blue]%} )"
# local ret_status="%(?::%{$fg_bold[blue]%}😠 )"
# local ret_status="%(?::%{$fg_bold[red]%}➜ )"
#local ret_status="%(?:%{$FG[247]%}➜ :%{$fg_bold[red]%}➜ )"

# Compact 1a path bar with >=40% screen width (52-col floor on MBA, 40% on wider displays,
# clamped to COLUMNS-2 so it never wraps/overflows when shrinking from 100% -> 50% width).
autoload -Uz add-zsh-hook
_andy_update_bar() {
    local p="${(%):-%~}"
    local target=$(( COLUMNS * 40 / 100 ))
    (( target < 52 )) && target=52
    (( target > COLUMNS - 2 )) && target=$(( COLUMNS - 2 ))
    local pad=$(( target - ${#p} ))
    (( pad < 1 )) && pad=1
    _andy_bar_pad="${(l:${pad}:: :)}"
}
add-zsh-hook precmd _andy_update_bar
_andy_update_bar

local _bar_bg=$'\e[48;5;234m'
local _bar_end=$'\e[0m'
PROMPT=$'\n'"%{${_bar_bg}%} ${ret_status}%{\$fg[yellow]%}%~\${_andy_bar_pad}%{${_bar_end}%}
%{\$fg[white]%}%{\$reset_color%} "
#╭─${ret_status}%{$fg[yellow]%}%~%{$reset_color%}
#╰─%{$fg[$CARETCOLOR]%}%{$reset_color%}'
#PROMPT2='%{$fg[white]%}%{$reset_color%}'

# Move git branch to right
#RPROMPT='%{$FG[008]%}%*%{$reset_color%}'
RPROMPT='%{$FG[008]%}$(git_prompt_info)  %*%{$reset_color%}'

# git theming
ZSH_THEME_GIT_PROMPT_PREFIX="%{$FG[008]%}"
#ZSH_THEME_GIT_PROMPT_PREFIX="%{$fg_bold[blue]%}%{$fg[blue]%}"
ZSH_THEME_GIT_PROMPT_SUFFIX="%{$FG[008]%}"
#ZSH_THEME_GIT_PROMPT_SUFFIX=",%{$reset_color%} "
ZSH_THEME_GIT_PROMPT_DIRTY=" %{$fg[yellow]%}U"
# ZSH_THEME_GIT_PROMPT_DIRTY=""
ZSH_THEME_GIT_PROMPT_CLEAN=""
#►▸
