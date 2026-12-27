# zsh: Linux (sway / i3) and macOS
is_darwin=0
[[ $(uname -s) == Darwin ]] && is_darwin=1

# ------------------------------------------------------------------ PATH
[[ -x /opt/homebrew/bin/brew ]] && eval "$(/opt/homebrew/bin/brew shellenv)"
typeset -U path
[[ -x /opt/local/bin/port ]] && path=(/opt/local/bin /opt/local/sbin $path) # MacPorts (Intel Mac)
path=("$HOME/.local/bin" $path "$HOME/go/bin")

# ------------------------------------------------------------------ oh-my-zsh
# Installed by install.sh (git clone); themes and plugins live in ~/.config/zsh.
ZSH=$HOME/.local/share/oh-my-zsh
ZSH_CUSTOM=$HOME/.config/zsh
ZSH_CACHE_DIR=$HOME/.cache/oh-my-zsh
ZSH_THEME="bira_mode_mygit"
DISABLE_AUTO_UPDATE="true"
# git: gco <branch>, gcb <new>, gf fetch, gl pull, gp push, gsta stash, gstp pop, gstl list
plugins=(git zsh-syntax-highlighting)
[[ -d $ZSH_CUSTOM/plugins/zsh-autosuggestions ]] && plugins+=(zsh-autosuggestions)
mkdir -p "$ZSH_CACHE_DIR" /tmp/mytmp

if [[ -r $ZSH/oh-my-zsh.sh ]]; then
	source "$ZSH/oh-my-zsh.sh"
else
	PROMPT='%F{green}%n@%m%f %F{blue}%~%f %# '
	echo "oh-my-zsh not installed: run install.sh from your dotfiles"
fi

# ------------------------------------------------------------------ settings
if (( $+commands[nvim] )); then export EDITOR=nvim; else export EDITOR=vim; fi
export VISUAL=$EDITOR

alias ll='ls -hlF' lla='ls -hAlF' lsa='ls -AF' la='ls -AF' l='ls -CF'
alias tmux='tmux -2'
alias aria2c='aria2c --summary-interval=0 --continue'
alias yt-dlp='yt-dlp --retries infinite'
# the Arch package names the Zed command zeditor
(( $+commands[zeditor] && ! $+commands[zed] )) && alias zed=zeditor

unsetopt sharehistory
setopt APPEND_HISTORY HIST_IGNORE_ALL_DUPS HIST_IGNORE_SPACE HIST_REDUCE_BLANKS

# ------------------------------------------------------------------ graphical session
# On tty1, start the session install.sh set up (~/.config/dotfiles/profile):
# wayland -> sway, i3 -> startx. Without the file: sway if it is installed.
if (( !is_darwin )) && [[ $(tty) == /dev/tty1 && -z $DISPLAY && -z $WAYLAND_DISPLAY ]]; then
	profile=$(cat ~/.config/dotfiles/profile 2>/dev/null)
	case ${profile:-wayland} in
	i3) (( $+commands[startx] )) && { echo "Starting i3..."; exec startx; } ;;
	# start-sway (linux/scripts): log in ~/.local/state/sway, the right GPU on NVIDIA laptops
	*) (( $+commands[sway] )) && { echo "Starting sway..."; (( $+commands[start-sway] )) && exec start-sway; exec sway 2>/dev/null; } ;;
	esac
fi

# ------------------------------------------------------------------ tmux
# Y: new session, a: attach, n: plain shell
if [[ $- == *i* && -z $TMUX && -z $SSH_CONNECTION && \
	-z $INTELLIJ_ENVIRONMENT_READER && -z $VSCODE_RESOLVING_ENVIRONMENT && -z $NVIM ]]; then
	echo -n 'Start tmux? [Y/n/a]: '
	read answer
	case $answer in
	a | A) exec tmux -2 attach ;;
	n | N) ;;
	*) exec tmux -2 ;;
	esac
fi

# ------------------------------------------------------------------ docker apps (Linux)
if (( !is_darwin )); then
	for f in ~/.config/docker/dockerfunc ~/.config/docker/dockerfunc_extra; do
		[[ -r $f ]] && source "$f"
	done
fi

# C/C++ builds that don't freeze the system (every CMake project):
#   cmake --build / ninja / make / ctest go through build-limit (shims first in PATH):
#   jobs, nice and on Linux a systemd scope with CPU and memory limits, by load profile:
#     build-load                show it      build-load low|medium|high|max   change it
#     build-load jobs 6|auto    fixed jobs   BUILD_LOAD=low cmake --build …    one build
#   system builds (sudo / root, DKMS kernel modules in updates, makepkg / yay / paru) always
#   run at full speed: every thread, no limits
#   every build ends with where the time went (compile / link / slowest); build-times: full
#   ccache for every configure (also old build folders; ccache -s: hit rate), mold (or lld)
#   as linker when installed (new build folders)
# Neovim does the same (lua/util/buildenv.lua; :BuildLoad, <leader>mL).
if [[ -x $HOME/.config/nvim/bin/build-limit ]]; then
  _shims=${XDG_DATA_HOME:-$HOME/.local/share}/build-limit/shims
  [[ -e $_shims/cmake ]] || $HOME/.config/nvim/bin/build-limit --shims >/dev/null
  path=("$_shims" "$HOME/.config/nvim/bin" $path)
  unset _shims
fi
if (( $+commands[ccache] )); then
  [[ -r $HOME/.config/ccache/ccache.conf ]] && export CCACHE_CONFIGPATH=$HOME/.config/ccache/ccache.conf
  export CMAKE_C_COMPILER_LAUNCHER="${CMAKE_C_COMPILER_LAUNCHER:-ccache}"
  export CMAKE_CXX_COMPILER_LAUNCHER="${CMAKE_CXX_COMPILER_LAUNCHER:-ccache}"
fi
if [[ $OSTYPE != darwin* && -z $LDFLAGS ]]; then
  if (( $+commands[mold] )); then export LDFLAGS=-fuse-ld=mold
  elif (( $+commands[ld.lld] )); then export LDFLAGS=-fuse-ld=lld; fi
fi

# OpenCode in the terminal uses the model picked in Neovim (<leader>am)
[[ -r $HOME/.local/share/nvim/ai/opencode.json ]] && export OPENCODE_CONFIG=$HOME/.local/share/nvim/ai/opencode.json

# machine-specific additions, not in git
[[ -r ~/.zshrc.local ]] && source ~/.zshrc.local
