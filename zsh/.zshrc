# ================
#    Oh-My-Zsh
# ================

typeset -g POWERLEVEL9K_INSTANT_PROMPT=quiet

# Enable Powerlevel10k instant prompt. Should stay close to the top of ~/.zshrc.
# Initialization code that may require console input (password prompts, [y/n]
# confirmations, etc.) must go above this block; everything else may go below.
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi
if [[ "$OSTYPE" == darwin* ]]; then
  source /opt/homebrew/share/powerlevel10k/powerlevel10k.zsh-theme
else
  source "$HOME/.oh-my-zsh/custom/themes/powerlevel10k/powerlevel10k.zsh-theme"
fi
export ZSH="$HOME/.oh-my-zsh"
ZSH_THEME=""
HYPHEN_INSENSITIVE="true"

zstyle ':omz:update' mode auto

ENABLE_CORRECTION="true"
plugins=(git)

source $ZSH/oh-my-zsh.sh

# To customize prompt, run `p10k configure` or edit ~/.p10k.zsh.
[[ ! -f ~/.p10k.zsh ]] || source ~/.p10k.zsh

# ========================
#    User Configuration
# ========================

# pipe cd find to fzf for directories 
function cdf() {
  local dir
  dir=$(fd --type d --max-depth 5 | fzf) && cd "$dir"
}

# Preferred editor for local and remote sessions
if [[ -n $SSH_CONNECTION ]]; then
  export EDITOR='vim'
else
  export EDITOR='nvim'
fi

# Compilation flags
export ARCHFLAGS="-arch $(uname -m)"

# ===============
#      FZF
# ===============
# fzf completions (Homebrew paths on macOS; `fzf --zsh` below covers Linux)
if [[ "$OSTYPE" == darwin* ]] && command -v brew >/dev/null; then
  source "$(brew --prefix)/opt/fzf/shell/completion.zsh"
  source "$(brew --prefix)/opt/fzf/shell/key-bindings.zsh"
fi


# Set up fzf key bindings and fuzzy completion
source <(fzf --zsh)

# Unbind default ALT-C key (Esc + c)
bindkey -r -M emacs '\ec'
bindkey -r -M vicmd '\ec'
bindkey -r -M viins '\ec'

# ==================
#   Config Aliases 
# ==================
alias zshconfig="nvim ~/.zshrc"
alias ohmyzsh="nvim ~/.oh-my-zsh"
alias nvimconfig="cd ~/.config/nvim/ && nvim ."
if [[ "$OSTYPE" == darwin* ]]; then
  alias ghosttyconfig="nvim ~/Library/Application\ Support/com.mitchellh.ghostty/config"
else
  alias ghosttyconfig="nvim ~/.config/ghostty/config"
fi
alias tmuxconfig="nvim ~/.config/tmux/tmux.conf"

# ================
#  Other Aliases
# ================
alias py="python3"
alias fzfprev="fzf --preview='bat --style=numbers --color=always {}'"
alias la=tree
alias cat=bat
alias gc="git commit -m"
alias glog="git log --oneline --graph --decorate --all -10"
alias ls="lsd"
alias td='nvim ~/Documents/Obsidian\ Vault/Daily\ Notes/todo.md'
alias proj='cd "$(find ~/Documents/Projects -mindepth 1 -maxdepth 1 -type d | fzf)"'
alias k='kubectl'
alias kctx='kubectx'
alias kns='kubens'
alias n='nvim .'
alias oc='opencode'
function occ() {
  OPENCODE_CONFIG="$HOME/.config/opencode/claude.json" opencode "$@"
}
alias logs="kubectl get deployments | awk 'NR>1 {print $1}' | fzf | xargs stern --output raw"
alias gg="lazygit"
alias sfy="spotify_player"
alias irc="senpai"

# This is a hack to get arount the stupid autocorrect behaviour here:
# ❯ go test ./... -v
# zsh: correct './...' to './..' [nyae]?
alias go='nocorrect go'

# ================
#  Global Aliases
# ================

alias -g J="| jq"
alias -g JL="| jless"
alias -g L="| less"
alias -g G="| rg "
alias -g D='$(basename "$PWD")'

# Copy and paste
if [[ "$OSTYPE" == darwin* ]]; then
  alias -g Cp="pbcopy"
  alias -g Ps="pbpaste"
else
  alias -g Cp="wl-copy"
  alias -g Ps="wl-paste"
fi

# ================
#  Suffix Aliases
# ================

# portable `open` (macOS provides it natively)
[[ "$OSTYPE" == darwin* ]] || alias open='xdg-open'

alias -g readme='cat README.md'
alias -s md='bat'
alias -s json='jless'
alias -s yaml='bat -l yaml'
alias -s yml='bat -l yaml'
alias -s go="$EDITOR"
alias -s py="$EDITOR"
alias -s rs="$EDITOR"
alias -s ts="$EDITOR"
alias -s js="$EDITOR"

alias -s mov='open'
alias -s jpeg='open'
alias -s png='open'
alias -s mp4='open'
alias -s wav='xxd'

# ==============
#   Functions
# ==============

# chpwd executes after a cd:
chpwd() {
  ls -a
}

gits() {
  local branch
  branch=$(git branch -a | fzf | xargs)
  if [[ -n "$branch" ]]; then
    # Remove 'remotes/origin/' prefix if present
    branch=${branch#remotes/origin/}
    echo "Switching to branch: $branch"
    git switch -t -c "$branch"
  else
    echo "No branch selected."
  fi
}

gh-release(){
  local branch
  branch="$(git branch --show-current)" 
  gh release create --target "$branch" --generate-notes --draft
}

# TFC funcs
tfc-cfg() {
  [[ -f ~/.tfc/config ]] || {
    print -u2 "Missing ~/.tfc/config"
    return 1
  }
  awk -F': ' -v key="$1" '$1 == key { print $2 }' ~/.tfc/config
}

tfc() {
  local method="$1" endpoint="$2" base_api token

  if [[ "$method" != "get" && "$method" != "post" ]] || [[ -z "$endpoint" ]]; then
    print -u2 "Usage: tfc {get|post} <endpoint> [curl arguments]"
    return 1
  fi

  shift 2
  base_api="$(tfc-cfg base_api)"
  token="$(tfc-cfg token)"

  if [[ "$method" == "post" ]]; then
    curl -X POST \
      -H "Authorization: Bearer $token" \
      -H "Content-Type: application/json" \
      "$base_api$endpoint" "$@"
  else
    curl -X GET -H "Authorization: Bearer $token" "$base_api$endpoint" "$@"
  fi
}

gocover() {
  local profile=$(mktemp)
  go test ./... -coverprofile="$profile" &&
    go tool cover -func="$profile" | tail -1
  rm -f "$profile"
}

# Dirs
alias ..="cd .."
alias ...="cd ../.."
alias ....="cd ../../.."
alias .....="cd ../../../.."
alias ......="cd ../../../../.."

# ========
#   TMUX
# ========
# Start tmux automatically if not already inside a tmux session but not on SSH
if command -v tmux &> /dev/null && [ -z "$TMUX" ] && [ ! -n $SSH_CONNECTION ] && [[ ${HERDR_ENV:-} != 1 ]]; then
    tmux
fi
# Keep session persistence in vscode/tmux
if [[ $TERM_PROGRAM == "vscode" && ${HERDR_ENV:-} != 1 ]]; then
  tmux new -As $(basename "$PWD")
fi

# ==========================
#  Vim Motions and cursor  
# ==========================
bindkey -v
function zle-keymap-select () {
case $KEYMAP in
vicmd) echo -ne '\e[1 q\e[?12l';; # block
viins|main) echo -ne '\e[5 q\e[?12l';; # beam
esac }
zle -N zle-keymap-select
zle-line-init() {
echo -ne "\e[5 q\e[?12l" }
zle -N zle-line-init
echo -ne '\e[5 q\e[?12l' # Use beam shape cursor on startup.
preexec() { echo -ne '\e[5 q\e[?12l' ;} # Use beam shape cursor for each new prompt.

# ======
#  Misc
# ======
export GOPATH=$HOME/go
export PATH=$PATH:$GOPATH/bin
[[ "$OSTYPE" == darwin* ]] && export PATH="$HOME/Library/Python/3.9/bin:$PATH"
export VISUAL='nvim'
export GOPRIVATE=github.com/nepgpe/*

autoload -U +X bashcompinit && bashcompinit
command -v terraform >/dev/null && complete -o nospace -C "$(command -v terraform)" terraform

bindkey "^X^E" edit-command-line

# Adding zoxide
eval "$(zoxide init zsh)"

if [ -f "$HOME/.local/bin/env" ]; then
  . "$HOME/.local/bin/env"
fi


# Yazi
function y() {
	local tmp="$(mktemp -t "yazi-cwd.XXXXXX")" cwd
	command yazi "$@" --cwd-file="$tmp"
	IFS= read -r -d '' cwd < "$tmp"
	[ "$cwd" != "$PWD" ] && [ -d "$cwd" ] && builtin cd -- "$cwd"
	command rm -f -- "$tmp"
}
# Added by git-ai installer on Tue 26 May 2026 22:05:47 AEST
[[ -d "$HOME/.git-ai/bin" ]] && export PATH="$HOME/.git-ai/bin:$PATH"

# AsyncAPI CLI Autocomplete

ASYNCAPI_AC_ZSH_SETUP_PATH="$HOME/Library/Caches/@asyncapi/cli/autocomplete/zsh_setup" && test -f $ASYNCAPI_AC_ZSH_SETUP_PATH && source $ASYNCAPI_AC_ZSH_SETUP_PATH; # asyncapi autocomplete setup

export PYENV_ROOT="$HOME/.pyenv"
[[ -d $PYENV_ROOT/bin ]] && export PATH="$PYENV_ROOT/bin:$PATH"
command -v pyenv >/dev/null && eval "$(pyenv init - zsh)"

eval "$(mise activate zsh)"

# Added by git-ai installer on Wed Oct  7 09:26:26 2026
export PATH="/home/hpalmer/.git-ai/bin:$PATH"

# opencode
export PATH=/home/hpalmer/.opencode/bin:$PATH
