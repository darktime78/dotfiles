#!/usr/bin/env bash
#
# install.sh: set up these dotfiles on Arch, Ubuntu (24.04+) or macOS.
#
#   ./install.sh                      sway + waybar on Linux, AeroSpace + SketchyBar on macOS
#   ./install.sh --profile i3         i3 + polybar (X11), the same look and keys as sway
#   ./install.sh --profile terminal   only zsh, tmux, vim / nvim, git (servers, WSL)
#   ./install.sh --profile mac-studio macOS on the Mac Studio AI server (mac-studio-ai-server)
#   ./install.sh --profile macbook    Intel MacBook, macOS 13+: like the Arch laptop, with
#                                     local models (arch-local-ai) and the Mac Studio.
#                                     Default on Intel. Packages from MacPorts, not Homebrew
#
# macOS: a menu picks the parts (the first time, or with --select; remembered in
# ~/.config/dotfiles/macos):
#   desktop    AeroSpace, SketchyBar, borders, Ghostty, Zed
#   dev        C/C++ (cmake, ninja, ccache, googletest, gcovr), LLVM, Python, lazygit, gh, OpenCode
#   defaults   macOS settings: keyboard, Finder, Dock, screenshots, trackpad (macos-defaults)
#   ai         Intel only: local models like on the Arch laptop (arch-local-ai, ~9 GB)
#   app:NAME   one app from install/packages/Brewfile.apps (iterm2, docker-desktop, firefox, ...)
# Profile macos: desktop dev defaults. macbook: the same + ai. mac-studio: the same + app:docker-desktop. terminal: none.
#
# Options
#   --os arch|ubuntu|macos   don't detect the system
#   --with A,B / --without A,B   macOS: add / leave out parts (no menu): --with app:iterm2
#   --select                 macOS: show the menu again
#   --links-only             no packages, no downloads: only link the config files
#   --yes                    no questions (git name/email stay a template)
#   --dry-run                show what would be done, change nothing
#   --unlink                 remove every link into this folder (backups stay)
#   --fonts                  only install / check Hack Nerd Font (squares instead of icons)
#
# Config files are linked one by one (~/.config/sway/config -> this folder), never
# whole folders, so programs that write into ~/.config never write into git.
# Anything in the way is moved to ~/.local/state/dotfiles/backup-DATE/.
# Safe to run again (after git pull, too): it only does what is missing. New files from a
# git am / pull / checkout get linked by themselves (git hooks in .githooks).
# Works with the old bash 3.2 of macOS.

set -uo pipefail

REPO=$(cd "$(dirname "$0")" && pwd -P)
ME=$(id -un) # not $USER: under runuser / sudo it can still be root
STATE=$HOME/.local/state/dotfiles
OLD_NAMES="My_linux_settings" # earlier names of this repo (any upper / lower case):
                              # their old links get cleaned up
# earlier places of this repo: where install.sh ran last time, and the usual ones
PREV_REPOS="$(cat "$STATE/repo" 2>/dev/null) $HOME/dotfiles $HOME/.dotfiles"
BACKUP=$STATE/backup-$(date +%Y%m%d-%H%M%S)
OS="" PROFILE="" LINKS_ONLY=0 YES=0 DRY=0 UNLINK=0 WITH="" WITHOUT="" SELECT=0 FONTS_ONLY=0

c_b=$'\e[1;34m' c_y=$'\e[1;33m' c_r=$'\e[1;31m' c_g=$'\e[1;32m' c_0=$'\e[0m'
step() { printf '\n%s==> %s%s\n' "$c_b" "$*" "$c_0"; }
info() { printf '    %s\n' "$*"; }
warn() { printf '%swarning:%s %s\n' "$c_y" "$c_0" "$*" >&2; WARNINGS+=("$*"); }
die() { printf '%serror:%s %s\n' "$c_r" "$c_0" "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }
# run CMD...: run it, or only print it with --dry-run
run() { if ((DRY)); then printf '    [dry-run] %s\n' "$*"; else "$@"; fi; }
WARNINGS=()

usage() { sed -n '3,/^$/p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }

while (($#)); do
	case $1 in
	--os) OS=${2:-}; shift ;;
	--profile) PROFILE=${2:-}; shift ;;
	--with) WITH+=" ${2:-}"; shift ;;
	--without) WITHOUT+=" ${2:-}"; shift ;;
	--select) SELECT=1 ;;
	--links-only) LINKS_ONLY=1 ;;
	--yes | -y) YES=1 ;;
	--dry-run | -n) DRY=1 ;;
	--unlink) UNLINK=1 ;;
	--fonts) FONTS_ONLY=1 ;;
	-h | --help) usage ;;
	*) echo "unknown option: $1" >&2; usage 2 ;;
	esac
	shift
done

# ---------------------------------------------------------------- system and profile
if [[ -z $OS ]]; then
	if [[ $(uname -s) == Darwin ]]; then
		OS=macos
	elif [[ -r /etc/os-release ]]; then
		# shellcheck source=/dev/null
		id=$(. /etc/os-release; echo "${ID:-} ${ID_LIKE:-}")
		case " $id " in
		*" arch "*) OS=arch ;;
		*" ubuntu "* | *" debian "*) OS=ubuntu ;;
		esac
	fi
	[[ -n $OS ]] || die "unknown system: use --os arch|ubuntu|macos"
fi
case $OS in arch | ubuntu | macos) ;; *) die "--os: arch, ubuntu or macos" ;; esac

MAC_CONF=$HOME/.config/dotfiles/macos # macOS: profile=... and parts=...
MAC_ARCH=$(uname -m) # x86_64: Intel. Homebrew builds no Intel packages since 2026: MacPorts
mac_saved() { sed -n "s/^$1=//p" "$MAC_CONF" 2>/dev/null | tail -n1; }
if [[ -z $PROFILE ]]; then
	if [[ $OS == macos ]]; then PROFILE=$(mac_saved profile)
		if [[ -z $PROFILE ]]; then [[ $MAC_ARCH == x86_64 ]] && PROFILE=macbook || PROFILE=macos; fi
	elif [[ -r $HOME/.config/dotfiles/profile ]]; then PROFILE=$(cat "$HOME/.config/dotfiles/profile")
	else PROFILE=wayland; fi
fi
case $OS:$PROFILE in
macos:macos | macos:mac-studio | macos:macbook | macos:terminal | arch:wayland | arch:i3 | arch:terminal | ubuntu:wayland | ubuntu:i3 | ubuntu:terminal) ;;
*) die "profile $PROFILE does not work on $OS (Linux: wayland, i3, terminal; macOS: macos, mac-studio, macbook, terminal)" ;;
esac
[[ $PROFILE == macbook && $MAC_ARCH != x86_64 ]] && die "profile macbook is for Intel Macs (this one: macos or mac-studio)"

# ---------------------------------------------------------------- macOS parts (menu)
APPS_FILE=$REPO/install/packages/Brewfile.apps
PARTS=""
has_part() { [[ " $PARTS " == *" $1 "* ]]; }
add_part() { has_part "$1" || PARTS="${PARTS:+$PARTS }$1"; }
del_part() { local p out=""; for p in $PARTS; do [[ $p == "$1" ]] || out="${out:+$out }$p"; done; PARTS=$out; }
app_names() { sed -n 's/^cask "\([^"]*\)".*/\1/p' "$APPS_FILE"; }
app_what() { sed -n "s/^cask \"$1\"[^#]*# *//p" "$APPS_FILE"; }
part_ok() {
	case $1 in
	desktop | dev | defaults) return 0 ;;
	ai) [[ $MAC_ARCH == x86_64 ]] ;;
	app:*) app_names | grep -qx "${1#app:}" ;;
	*) return 1 ;;
	esac
}
part_what() {
	case $1 in
	desktop) echo "AeroSpace, SketchyBar, borders, Ghostty, Zed" ;;
	dev) echo "C/C++, LLVM (libFuzzer), Python, lazygit, gh, git-lfs, OpenCode" ;;
	ai) echo "local models: Qwen for agents, chat, autocomplete (~9 GB), Mac Studio when it is on" ;;
	defaults) echo "macOS settings: keyboard, Finder, Dock, screenshots, trackpad (undo: macos-defaults restore)" ;;
	app:*) app_what "${1#app:}" ;;
	esac
}
choose_parts() { # numbered list, numbers toggle, Enter keeps
	local all p i ans n
	all="desktop dev defaults"
	[[ $MAC_ARCH == x86_64 ]] && all="$all ai"
	for p in $(app_names); do all="$all app:$p"; done
	while :; do
		printf '\n    macOS, profile %s: what to set up (numbers switch, Enter: go on)\n' "$PROFILE"
		i=0
		for p in $all; do
			i=$((i + 1))
			if has_part "$p"; then n="[x]"; else n="[ ]"; fi
			printf '    %2d %s %-24s %s\n' "$i" "$n" "$p" "$(part_what "$p")"
		done
		read -r -p "    > " ans </dev/tty || ans=""
		[[ -z $ans ]] && break
		for n in ${ans//,/ }; do
			i=0
			for p in $all; do
				i=$((i + 1))
				[[ $i == "$n" ]] || continue
				if has_part "$p"; then del_part "$p"; else add_part "$p"; fi
			done
		done
	done
}
if [[ $OS == macos ]]; then
	case $PROFILE in
	macos) DEFAULT_PARTS="desktop dev defaults" ;;
	macbook) DEFAULT_PARTS="desktop dev defaults ai" ;;
	mac-studio) DEFAULT_PARTS="desktop dev defaults app:docker-desktop" ;;
	*) DEFAULT_PARTS="" ;;
	esac
	saved=0
	if [[ -r $MAC_CONF ]] && [[ $(mac_saved profile) == "$PROFILE" ]]; then
		PARTS=$(mac_saved parts) saved=1
	else
		PARTS=$DEFAULT_PARTS
	fi
	for p in ${WITH//,/ }; do part_ok "$p" || die "--with $p: desktop, dev, defaults, ai (Intel) or app:NAME ($(app_names | tr '\n' ' '))"; add_part "$p"; done
	for p in ${WITHOUT//,/ }; do part_ok "$p" || die "--without $p: desktop, dev, defaults, ai (Intel) or app:NAME"; del_part "$p"; done
	if ((!FONTS_ONLY)) && { ((SELECT)) || { ((!saved)) && [[ -z $WITH$WITHOUT ]]; }; }; then
		if ((!YES)) && [[ -t 0 ]]; then choose_parts; fi
	fi
	# remembered, except from the git hook's quiet --links-only run (that is no choice)
	if ((!DRY)) && ((!UNLINK)) && ((!FONTS_ONLY)) && { ((!LINKS_ONLY)) || ((saved || SELECT)) || [[ -n $WITH$WITHOUT ]]; }; then
		mkdir -p "${MAC_CONF%/*}"
		printf 'profile=%s\nparts=%s\n' "$PROFILE" "$PARTS" >"$MAC_CONF"
	fi
elif [[ -n $WITH$WITHOUT ]] || ((SELECT)); then
	die "--with, --without, --select: macOS only (Linux: --profile)"
fi

# which folders get linked into $HOME
PKGS="common/zsh common/tmux common/vim common/git common/clang-format common/nvim common/ccache common/scripts"
case $PROFILE in
wayland | i3)
	PKGS+=" common/alacritty common/ghostty linux/rofi linux/fontconfig linux/ncmpcpp"
	PKGS+=" linux/scripts linux/systemd linux/docker"
	;;
terminal) [[ $OS != macos ]] && PKGS+=" linux/scripts linux/systemd linux/docker" ;;
esac
MAC_DESKTOP_PKGS="common/alacritty common/ghostty macos/aerospace macos/sketchybar"
if [[ $OS == macos ]]; then
	PKGS+=" macos/scripts"
	has_part desktop && PKGS+=" $MAC_DESKTOP_PKGS"
fi
case $PROFILE in
wayland) PKGS+=" wayland/sway wayland/waybar wayland/mako" ;;
i3) PKGS+=" i3/i3 i3/polybar i3/dunst i3/picom i3/x11" ;;
esac
DESKTOP=0
[[ $PROFILE == wayland || $PROFILE == i3 ]] && DESKTOP=1

# ---------------------------------------------------------------- links
# absolute path a link points to (relative stow links too), folders resolved
abs_target() {
	local t d
	t=$(readlink "$1") || return 1
	case $t in /*) ;; *) t=$(dirname "$1")/$t ;; esac
	if d=$(cd "$(dirname "$t")" 2>/dev/null && pwd -P); then echo "$d/$(basename "$t")"; else echo "$t"; fi
}
# inside this repo, or inside an old clone of it (~/My_linux_settings)?
in_tree() { # absolute path
	local n hit=1
	[[ $1/ == "$REPO/"* ]] && return 0
	for n in $PREV_REPOS; do [[ $n != "$REPO" && $1/ == "$n/"* ]] && return 0; done
	shopt -s nocasematch # ~/My_linux_Settings is an old clone too
	for n in $OLD_NAMES; do [[ $1/ == *"/$n/"* ]] && hit=0; done
	shopt -u nocasematch
	return $hit
}
# a link of ours: points into this repo (or an old clone of it)
ours() { local t; t=$(abs_target "$1") || return 1; in_tree "$t"; }
# a path that is (through links) inside this repo or an old clone
in_repo() {
	local d
	d=$(cd "$(dirname "$1")" 2>/dev/null && pwd -P) || return 1
	in_tree "$d"
}

# where links can be: $HOME itself, and below every top-level name the packages use
# (.config, .local, .vim, .ncmpcpp ...), not the whole home
scan_links() {
	local top
	find "$HOME" -maxdepth 1 -type l 2>/dev/null
	# (not ~/.local/state/dotfiles: the backups stay as they are)
	for top in .config .local $(cd "$REPO" && ls -A common/* linux/* wayland/* i3/* macos/* 2>/dev/null | grep '^\.' | sort -u); do
		[[ -d $HOME/$top && ! -L $HOME/$top ]] && find "$HOME/$top" -maxdepth 6 -path "$STATE" -prune -o -type l -print 2>/dev/null
	done | sort -u
}

# broken links left by an older layout or name of these dotfiles (stow, makelinks.sh,
# My_linux_settings): e.g. ../My_linux_settings/sway/sway that points to nothing now
remove_stale() {
	local l t abs n=0 name
	name=$(basename "$REPO")
	while IFS= read -r l; do
		t=$(readlink "$l") || continue
		case $t in /*) abs=$t ;; *) abs=$(dirname "$l")/$t ;; esac
		if [[ -e $l ]]; then
			# working link into an old clone (~/My_linux_settings): the new links replace it
			abs=$(abs_target "$l")
			[[ $abs != "$REPO/"* ]] && in_tree "$abs" || continue
		elif ! { [[ $abs == *"/$name/"* ]] || in_tree "$abs"; }; then
			continue
		fi
		run rm -f "$l"; n=$((n + 1))
	done < <(scan_links)
	((n)) && info "removed $n old link(s) (old layout or old folder)"
	return 0
}

backup() { # path relative-name
	run mkdir -p "$(dirname "$BACKUP/$2")"
	run mv "$1" "$BACKUP/$2"
	info "backup: ~/$2 -> ${BACKUP/#$HOME/~}/$2"
}

# a folder on the way to a link must be a real folder, not a link into this repo
# (stow "folded" whole folders: writing there would write into git)
real_dirs() { # relative path of the file
	local d=$HOME part rest=$1 r=""
	while [[ $rest == */* ]]; do
		part=${rest%%/*}; rest=${rest#*/}
		d=$d/$part r=${r:+$r/}$part
		if [[ -L $d ]] && ours "$d"; then
			run rm -f "$d"            # old folder link into this repo / an old clone
		elif [[ -L $d && ! -d $d ]]; then
			backup "$d" "$r"          # broken folder link, or a link to a file
		elif [[ -e $d && ! -d $d ]]; then
			backup "$d" "$r"          # a file where a folder must be
		fi
	done
	run mkdir -p "$(dirname "$HOME/$1")"
}

LINKED=0
link_one() { # file-in-repo path-below-home
	local src=$1 rel=$2 dst=$HOME/$2
	if [[ -L $dst && $(readlink "$dst") == "$src" ]]; then return 0; fi
	if ! real_dirs "$rel"; then warn "could not create the folder for ~/$rel"; return 0; fi
	# never move or replace a file of this repo (a folder link we could not undo)
	if ((!DRY)) && in_repo "$dst"; then die "~/$rel is inside $REPO (a link to a folder?): remove that link and run again"; fi
	if [[ -L $dst ]] && ours "$dst"; then
		run rm -f "$dst" # our own link from an older layout or clone: just replace it
	elif [[ -e $dst || -L $dst ]]; then
		backup "$dst" "$rel"
	fi
	if run ln -s "$src" "$dst"; then LINKED=$((LINKED + 1)); else warn "could not link ~/$rel"; fi
}

link_pkg() { # folder of this repo, mirroring $HOME
	local src
	while IFS= read -r src; do
		link_one "$src" "${src#"$REPO/$1/"}"
	done < <(find "$REPO/$1" \( -type f -o -type l \) ! -name '.DS_Store' | sort)
}

if ((UNLINK)); then
	step "Removing the links into $REPO"
	n=0
	while IFS= read -r l; do
		if ours "$l"; then run rm -f "$l"; n=$((n + 1)); fi
	done < <(scan_links)
	info "$n link(s) removed. Backups: $STATE/"
	exit 0
fi

# ---------------------------------------------------------------- packages
read_list() { # file: package names without comments
	sed -e 's/#.*//' -e 's/[[:space:]]//g' "$1" | grep -v '^$'
}

# System updates on Arch: builds at full speed and nothing of the user's in root's builds.
# - sudo gets the system PATH (yay -> sudo pacman -> DKMS ran the user's build-limit shims)
# - DKMS compresses its modules fast (the NVIDIA module at maximum: minutes per kernel)
# - a pacman hook holds the performance profile and blocks sleep while kernel modules build
# - yay installs repo and AUR packages in one transaction: a new kernel and a new NVIDIA
#   driver build the module and the initramfs once, not twice
system_updates_arch() {
	local s=$REPO/install/system tmp=/etc/sudoers.d/20-secure-path.new
	if ((DRY)); then
		printf '    [dry-run] sudoers: system PATH for sudo (/etc/sudoers.d/20-secure-path)\n'
	elif ! sudo cmp -s "$s/sudoers-secure-path" /etc/sudoers.d/20-secure-path 2>/dev/null; then
		if ! have visudo; then
			warn "visudo missing: sudo keeps the user's PATH (/etc/sudoers.d/20-secure-path not written)"
		else
			# a broken sudoers locks sudo: the file is checked alone, then the whole config,
			# and taken out again if that fails. ".new" in the name: sudo ignores it meanwhile.
			info "sudo: the system PATH for root's commands (/etc/sudoers.d/20-secure-path)"
			if sudo install -D -m 0440 -o root -g root "$s/sudoers-secure-path" "$tmp" &&
				sudo visudo -cqf "$tmp" && sudo mv -f "$tmp" /etc/sudoers.d/20-secure-path; then
				sudo visudo -cq || { sudo rm -f /etc/sudoers.d/20-secure-path; warn "sudoers check failed: 20-secure-path taken out again"; }
			else
				sudo rm -f "$tmp"
				warn "sudoers-secure-path: not installed (visudo check failed)"
			fi
		fi
	fi
	if ! cmp -s "$s/dkms-fast.conf" /etc/dkms/framework.conf.d/dotfiles-fast.conf; then
		info "DKMS: fast module compression (/etc/dkms/framework.conf.d/dotfiles-fast.conf)"
		run sudo install -Dm644 "$s/dkms-fast.conf" /etc/dkms/framework.conf.d/dotfiles-fast.conf || warn "could not write the DKMS setting"
	fi
	if ! cmp -s "$s/update-full-speed" /usr/local/lib/dotfiles/update-full-speed ||
		! cmp -s "$s/update-full-speed.hook" /etc/pacman.d/hooks/10-update-full-speed.hook; then
		info "updates with kernel modules: performance profile, no sleep (pacman hook 10-update-full-speed)"
		run sudo install -Dm755 "$s/update-full-speed" /usr/local/lib/dotfiles/update-full-speed &&
			run sudo install -Dm644 "$s/update-full-speed.hook" /etc/pacman.d/hooks/10-update-full-speed.hook ||
			warn "could not install the update-full-speed hook"
	fi
	if have yay && ! grep -qs '"combinedupgrade": true' "${XDG_CONFIG_HOME:-$HOME/.config}/yay/config.json"; then
		info "yay: repo and AUR packages in one transaction (--combinedupgrade)"
		run yay -Y --combinedupgrade --save || warn "yay --combinedupgrade --save failed"
	fi
}

packages_arch() {
	local f p want=() repo=() aur=()
	for f in arch.txt; do want+=($(read_list "$REPO/install/packages/$f")); done
	if ((DESKTOP)); then
		want+=($(read_list "$REPO/install/packages/arch-desktop.txt"))
		want+=($(read_list "$REPO/install/packages/arch-$PROFILE.txt"))
	fi
	for p in "${want[@]}"; do
		if pacman -Si "$p" >/dev/null 2>&1 || pacman -Sg "$p" >/dev/null 2>&1; then repo+=("$p"); else aur+=("$p"); fi
	done
	local jobs=$REPO/install/system/makepkg-jobs.conf
	if ! cmp -s "$jobs" /etc/makepkg.conf.d/jobs.conf; then
		info "package builds (makepkg, yay) on every thread: /etc/makepkg.conf.d/jobs.conf"
		run sudo install -Dm644 "$jobs" /etc/makepkg.conf.d/jobs.conf || warn "could not write /etc/makepkg.conf.d/jobs.conf"
	fi
	system_updates_arch
	# NVIDIA: keep video memory over sleep (black screen after waking up otherwise)
	if [[ -f /usr/lib/systemd/system/nvidia-suspend.service && ! -f /etc/modprobe.d/nvidia-sleep.conf ]]; then
		info "NVIDIA sleep: video memory kept over sleep (sleep-check fix nvidia)"
		run "$REPO/linux/scripts/.local/bin/sleep-check" fix nvidia || warn "sleep-check fix nvidia failed"
	fi
	info "pacman: ${#repo[@]} packages (also updates the system: Arch has no partial upgrades)"
	local confirm=()
	((YES)) && confirm=(--noconfirm)
	run sudo pacman -Syu --needed "${confirm[@]}" "${repo[@]}" || warn "pacman failed"
	if ((${#aur[@]})); then
		if have yay; then
			info "AUR (yay): ${aur[*]}"
			for p in "${aur[@]}"; do
				run yay -S --needed --noconfirm --answerdiff None --answerclean None "$p" ||
					warn "AUR package $p not installed"
			done
		else
			warn "not in the repos, install from the AUR: ${aur[*]}"
		fi
	fi
}

packages_ubuntu() {
	local p want=() ok=() missing=()
	want+=($(read_list "$REPO/install/packages/ubuntu.txt"))
	if ((DESKTOP)); then
		want+=($(read_list "$REPO/install/packages/ubuntu-desktop.txt"))
		want+=($(read_list "$REPO/install/packages/ubuntu-$PROFILE.txt"))
	fi
	run sudo apt-get update -q
	for p in "${want[@]}"; do
		if apt-cache show "$p" >/dev/null 2>&1; then ok+=("$p"); else missing+=("$p"); fi
	done
	((${#missing[@]})) && warn "not in your apt sources: ${missing[*]} (most are in \"universe\": sudo add-apt-repository universe, then run this again)"
	info "apt: ${#ok[@]} packages"
	local confirm=()
	((YES)) && confirm=(-y)
	run sudo apt-get install --no-install-recommends "${confirm[@]}" "${ok[@]}" || warn "apt-get failed"

	# Debian names fd "fdfind"
	if have fdfind && ! have fd; then run mkdir -p "$HOME/.local/bin"; run ln -sf "$(command -v fdfind)" "$HOME/.local/bin/fd"; fi

	# Alacritty: the config is TOML, which needs 0.13+ (Ubuntu 24.04 has 0.12)
	if ((DESKTOP)); then
		local v
		v=$(apt-cache policy alacritty 2>/dev/null | awk '/Candidate:/ {print $2}')
		if [[ -n $v && $v != "(none)" ]] && dpkg --compare-versions "$v" ge 0.13; then
			run sudo apt-get install "${confirm[@]}" alacritty
		elif have alacritty; then
			info "alacritty: already installed"
		elif have snap; then
			info "alacritty: apt has ${v:-none}, the config needs 0.13+: installing the snap"
			run sudo snap install alacritty --classic || warn "snap install alacritty failed"
		else
			warn "install Alacritty 0.13 or newer by hand (the apt one is too old)"
		fi
	fi
	fonts_download

	# Zed: no Ubuntu package; zed.dev's own install script (~/.local/zed.app, updates itself)
	if ((DESKTOP)) && ! have zed && ! have zeditor && [[ ! -x $HOME/.local/bin/zed ]]; then
		info "Zed: zed.dev install script"
		if ((!DRY)); then
			curl -fsSL https://zed.dev/install.sh | sh >/dev/null || warn "Zed install failed (https://zed.dev/docs/linux)"
			local app=$HOME/.local/zed.app desk=$HOME/.local/share/applications/dev.zed.Zed.desktop
			if [[ ! -f $desk && -f $app/share/applications/dev.zed.Zed.desktop ]]; then
				install -D "$app/share/applications/dev.zed.Zed.desktop" -t "$HOME/.local/share/applications"
				sed -i -e "s|Icon=zed|Icon=$app/share/icons/hicolor/512x512/apps/zed.png|" \
					-e "s|Exec=zed|Exec=$app/bin/zed|" "$desk"
			fi
			ZED_AUTO_UPDATE=true
		fi
	fi
}
ZED_AUTO_UPDATE=false

# Hack Nerd Font from the nerd-fonts releases (Ubuntu has no package for it)
fonts_download() {
	local dir=$HOME/.local/share/fonts/HackNerdFont tmp
	# Propo is in nerd-fonts 3 only (waybar's icons); an older copy gets replaced
	if fc-list 2>/dev/null | grep -q 'Hack Nerd Font Propo'; then return 0; fi
	info "Hack Nerd Font -> $dir"
	((DRY)) && return 0
	tmp=$(mktemp -d)
	if curl -fsSL -o "$tmp/Hack.tar.xz" https://github.com/ryanoasis/nerd-fonts/releases/latest/download/Hack.tar.xz &&
		mkdir -p "$dir" && tar -xJf "$tmp/Hack.tar.xz" -C "$dir"; then
		fc-cache -f "$dir" >/dev/null
	else
		warn "could not download Hack Nerd Font (https://www.nerdfonts.com/font-downloads)"
	fi
	rm -rf "$tmp"
}

# ---- Intel Macs: MacPorts (still builds Intel packages) + the makers' own downloads
MACPORTS_VERSION=2.12.7 # the first install; `port selfupdate` keeps it current
GHOSTTY_VERSION=1.4.0   # supports macOS 13; a later release will not
AEROSPACE_VERSION=v0.23.0-Beta

macports_bootstrap() {
	PATH="/opt/local/bin:/opt/local/sbin:$PATH"
	have port && return 0
	local ver name pkg
	ver=$(sw_vers -productVersion)
	case ${ver%%.*} in
	13) name=13-Ventura ;; 14) name=14-Sonoma ;; 15) name=15-Sequoia ;; 26) name=26-Tahoe ;;
	*) die "install MacPorts for macOS $ver by hand, then run this again: https://www.macports.org/install.php" ;;
	esac
	pkg=$(mktemp -d "${TMPDIR:-/tmp}/macports.XXXXXX")/MacPorts-$MACPORTS_VERSION-$name.pkg
	info "MacPorts $MACPORTS_VERSION ($name)"
	run curl -fL --progress-bar -o "$pkg" "https://github.com/macports/macports-base/releases/download/v$MACPORTS_VERSION/${pkg##*/}" ||
		die "MacPorts: download failed (https://www.macports.org/install.php)"
	((DRY)) || pkgutil --check-signature "$pkg" >/dev/null || die "MacPorts: the installer's signature is not valid, not installing it"
	run sudo installer -pkg "$pkg" -target / || die "MacPorts did not install"
	rm -rf "${pkg%/*}"
}

# mac_app NAME.app URL: a signed app from its maker into /Applications (dmg or zip)
mac_app() {
	local app=$1 url=$2 tmp src mnt=""
	if [[ -d /Applications/$app ]]; then info "$app is already there"; return 0; fi
	info "$app: ${url##*/}"
	((DRY)) && { printf '    [dry-run] install %s\n' "$url"; return 0; }
	tmp=$(mktemp -d "${TMPDIR:-/tmp}/app.XXXXXX")
	if ! curl -fL --progress-bar -o "$tmp/file" "$url"; then
		warn "$app: download failed: $url"; rm -rf "$tmp"; return 0
	fi
	case $url in
	*.dmg) mnt=$tmp/mnt; mkdir "$mnt"; hdiutil attach -quiet -nobrowse -readonly -mountpoint "$mnt" "$tmp/file" || mnt="" ;;
	*) ditto -x -k "$tmp/file" "$tmp/x" ;;
	esac
	src=$(find "$tmp" -maxdepth 4 -name "$app" -type d 2>/dev/null | head -n1)
	if [[ -n $src ]] && codesign --verify --deep "$src" 2>/dev/null; then
		ditto "$src" "/Applications/$app" || warn "$app: could not copy to /Applications"
		# AeroSpace: its command line tool is next to the app
		[[ -x ${src%/*}/bin/aerospace ]] && mkdir -p "$HOME/.local/bin" && install -m 755 "${src%/*}/bin/aerospace" "$HOME/.local/bin/aerospace"
	else
		warn "$app: not in the download or its signature is broken, not installed: $url"
	fi
	[[ -n $mnt ]] && hdiutil detach -quiet "$mnt"
	rm -rf "$tmp"
	return 0
}

packages_macports() {
	local d=$REPO/install/packages list p
	macports_bootstrap
	info "parts: ${PARTS:-base only} (change: ./install.sh --select)"
	run sudo port selfupdate || warn "port selfupdate failed"
	list=$(read_list "$d/macports.txt")
	has_part desktop && list="$list $(read_list "$d/macports-desktop.txt")"
	has_part dev && list="$list $(read_list "$d/macports-dev.txt")"
	# one at a time: a port that fails does not stop the others
	for p in $list; do
		((DRY)) || ! port -q installed "$p" 2>/dev/null | grep '(active)' >/dev/null || continue
		run sudo port -N install "$p" || warn "port install $p failed"
	done
	if has_part desktop; then
		mac_app AeroSpace.app "https://github.com/nikitabobko/AeroSpace/releases/download/$AEROSPACE_VERSION/AeroSpace-$AEROSPACE_VERSION.zip"
		mac_app Ghostty.app "https://release.files.ghostty.org/$GHOSTTY_VERSION/Ghostty.dmg"
	fi
	for p in $PARTS; do
		[[ $p == app:* ]] && warn "$p: on an Intel Mac download it from its maker: $(app_what "${p#app:}")"
	done
	return 0
}

# Hack Nerd Font on macOS, every profile and part: Ghostty / Alacritty, tmux's powerline
# arrows, Neovim's icons, SketchyBar (Propo), Zed (Mono). Apple silicon: Homebrew's cask
# (in the base Brewfile); Intel, or when that did not work: the nerd-fonts release into
# ~/Library/Fonts. Checked by its files afterwards either way.
MAC_FONTS="HackNerdFont-Regular HackNerdFont-Bold HackNerdFontMono-Regular HackNerdFontPropo-Regular"
mac_fonts_missing() { # prints the missing font files
	local f d ok
	for f in $MAC_FONTS; do
		ok=0
		for d in "$HOME/Library/Fonts" /Library/Fonts; do
			[[ -f $d/$f.ttf ]] && { ok=1; break; }
		done
		((ok)) || printf '%s ' "$f"
	done
}
fonts_macos() {
	local miss tmp cask=font-hack-nerd-font
	miss=$(mac_fonts_missing)
	if [[ -z $miss ]]; then info "Hack Nerd Font: installed"; return 0; fi
	info "Hack Nerd Font: missing ${miss% }"
	if ((DRY)); then printf '    [dry-run] install Hack Nerd Font into ~/Library/Fonts\n'; return 0; fi
	if [[ $MAC_ARCH != x86_64 ]] && have brew; then
		if brew list --cask "$cask" >/dev/null 2>&1; then
			# installed but files missing: an old version (no Propo) or deleted files
			brew upgrade --cask "$cask" >/dev/null 2>&1
			[[ -n $(mac_fonts_missing) ]] && brew reinstall --cask "$cask"
		else
			brew install --cask "$cask"
		fi
	fi
	if [[ -n $(mac_fonts_missing) ]]; then
		info "Hack Nerd Font: nerd-fonts release -> ~/Library/Fonts"
		tmp=$(mktemp -d "${TMPDIR:-/tmp}/font.XXXXXX")
		if curl -fsSL -o "$tmp/Hack.tar.xz" https://github.com/ryanoasis/nerd-fonts/releases/latest/download/Hack.tar.xz &&
			mkdir -p "$tmp/x" "$HOME/Library/Fonts" && tar -xJf "$tmp/Hack.tar.xz" -C "$tmp/x"; then
			find "$tmp/x" -name 'HackNerdFont*.ttf' -exec cp -f {} "$HOME/Library/Fonts/" \;
		fi
		rm -rf "$tmp"
	fi
	miss=$(mac_fonts_missing)
	if [[ -n $miss ]]; then
		warn "Hack Nerd Font still missing: ${miss% } (https://www.nerdfonts.com/font-downloads)"
		return 1
	fi
	info "Hack Nerd Font: installed. Quit and reopen the terminal (Cmd+Q)"
	info "Terminal.app / iTerm2: Settings > Profiles > Text > Font: Hack Nerd Font Mono"
	if pgrep -x sketchybar >/dev/null 2>&1; then sketchybar --reload >/dev/null 2>&1; fi
	return 0
}

packages_macos() {
	# clang, swift, git, make, lldb: Apple's Command Line Tools (or Xcode); Homebrew needs them too
	if ! xcode-select -p >/dev/null 2>&1; then
		xcode-select --install 2>/dev/null || true
		die "install Apple's Command Line Tools in the window that opened (clang, swift, git), then run ./install.sh again"
	fi
	if [[ $MAC_ARCH == x86_64 ]]; then packages_macports; return; fi
	if ! have brew; then
		[[ -x /opt/homebrew/bin/brew ]] && eval "$(/opt/homebrew/bin/brew shellenv)"
	fi
	have brew || die 'install Homebrew first: /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'
	# one Brewfile from the base and the chosen parts (install/packages/Brewfile*)
	local d=$REPO/install/packages f p
	f=$(mktemp "${TMPDIR:-/tmp}/dotfiles-Brewfile.XXXXXX")
	cat "$d/Brewfile" >"$f"
	has_part desktop && cat "$d/Brewfile.desktop" >>"$f"
	has_part dev && cat "$d/Brewfile.dev" >>"$f"
	for p in $PARTS; do
		[[ $p == app:* ]] && grep "^cask \"${p#app:}\"" "$APPS_FILE" >>"$f"
	done
	info "parts: ${PARTS:-base only} (change: ./install.sh --select)"
	# Homebrew 6+ loads nothing from a third-party tap it was not told to trust: trust only
	# the packages chosen here (OWNER/TAP/NAME in the Brewfiles), never a whole tap
	if brew trust --help >/dev/null 2>&1; then
		local kind name
		while read -r kind name; do
			run brew tap "${name%/*}" >/dev/null 2>&1 || true
			run brew trust "--$kind" "$name" >/dev/null 2>&1 || warn "brew trust --$kind $name failed"
		done < <(sed -nE 's/^(brew|cask) "([^"/]+\/[^"/]+\/[^"]+)".*/\1 \2/p' "$f" | sed 's/^brew /formula /')
	fi
	run brew bundle --file "$f" || warn "brew bundle: some packages failed"
	rm -f "$f"
}

# ---------------------------------------------------------------- shell
setup_zsh() {
	local omz=$HOME/.local/share/oh-my-zsh plugins=$HOME/.config/zsh/plugins p
	if [[ ! -d $omz ]]; then
		info "oh-my-zsh -> ${omz/#$HOME/~}"
		run git clone -q --depth 1 https://github.com/ohmyzsh/ohmyzsh.git "$omz" || warn "oh-my-zsh: clone failed"
	fi
	for p in zsh-syntax-highlighting zsh-autosuggestions; do
		[[ -d $plugins/$p ]] && continue
		info "zsh plugin $p"
		run git clone -q --depth 1 "https://github.com/zsh-users/$p.git" "$plugins/$p" || warn "$p: clone failed"
	done
	local zsh
	zsh=$(command -v zsh) || return 0
	if [[ $(basename "${SHELL:-}") != zsh ]]; then
		info "login shell -> $zsh"
		if ((YES)); then run sudo chsh -s "$zsh" "$ME" || warn "chsh failed: chsh -s $zsh"
		else run chsh -s "$zsh" || warn "chsh failed: chsh -s $zsh"; fi
	fi
}

# ---------------------------------------------------------------- files that stay local
# write FILE once (never overwritten: they are yours)
local_file() { # path content
	[[ -e $1 ]] && return 0
	info "new: ${1/#$HOME/~}"
	((DRY)) && return 0
	mkdir -p "$(dirname "$1")"
	printf '%s\n' "$2" >"$1"
}

local_files() {
	local name="" email=""
	if [[ ! -e $HOME/.gitconfig.local ]] && ((!YES)) && [[ -t 0 ]]; then
		read -r -p "    git user name (empty: later): " name
		[[ -n $name ]] && read -r -p "    git email: " email
	fi
	if [[ -n $name ]]; then
		local_file "$HOME/.gitconfig.local" "$(printf '[user]\n\tname = %s\n\temail = %s' "$name" "$email")"
	else
		local_file "$HOME/.gitconfig.local" "$(printf '# your git identity (included by ~/.gitconfig, not in git)\n#[user]\n#\tname = Your Name\n#\temail = you@example.com')"
	fi

	if [[ $OS == macos ]]; then
		local_file "$HOME/.config/alacritty/local.toml" "$(printf '# this Mac only\n[font]\nsize = 14.0\n\n[window]\noption_as_alt = "Both"')"
		local_file "$HOME/.config/ghostty/local" "$(printf '# this Mac only\nfont-size = 14')"
	else
		local_file "$HOME/.config/alacritty/local.toml" "# this machine only, e.g. [font] size = 12.0"
		local_file "$HOME/.config/ghostty/local" "# this machine only, e.g. font-size = 12"
	fi
	# Zed changes its settings file itself, so it is a copy (once), not a link
	if ((DESKTOP)) || { [[ $OS == macos ]] && has_part desktop; }; then
		local zs=$HOME/.config/zed/settings.json
		if [[ ! -e $zs ]]; then
			info "new: ~/.config/zed/settings.json (Hack fonts, dark, no telemetry)"
			((DRY)) || { mkdir -p "${zs%/*}"; sed "s/\"auto_update\": false/\"auto_update\": $ZED_AUTO_UPDATE/" \
				"$REPO/install/templates/zed/settings.json" >"$zs"; }
		fi
	fi
	[[ $PROFILE == wayland ]] && local_file "$HOME/.config/sway/config.local" "# this machine only (outputs, input), included by ~/.config/sway/config"
	[[ $PROFILE == i3 ]] && local_file "$HOME/.config/i3/config.local" "# this machine only, included by ~/.config/i3/config"
	if ((DESKTOP)); then
		if [[ $(cat "$HOME/.config/dotfiles/profile" 2>/dev/null) != "$PROFILE" ]]; then
			info "session on tty1: $PROFILE (~/.config/dotfiles/profile)"
			((DRY)) || { mkdir -p "$HOME/.config/dotfiles"; echo "$PROFILE" >"$HOME/.config/dotfiles/profile"; }
		fi
	fi
	return 0
}

# ---------------------------------------------------------------- Linux desktop extras
linux_extras() {
	local bin=$HOME/.local/bin

	if [[ $PROFILE == wayland ]] && [[ ! -x $bin/sway_independent_layouts ]]; then
		if have go && ((!LINKS_ONLY)); then
			info "keyboard layout per window: sway_independent_layouts (go install)"
			run env GOBIN="$bin" go install github.com/HardDie/sway_independent_layouts@latest ||
				warn "sway_independent_layouts did not build"
		else
			info "skipped sway_independent_layouts (needs go)"
		fi
	fi

	if [[ $PROFILE == i3 ]] && ((!LINKS_ONLY)) &&
		! cmp -s "$REPO/i3/system/30-touchpad.conf" /etc/X11/xorg.conf.d/30-touchpad.conf; then
		info "touchpad tap-to-click: /etc/X11/xorg.conf.d/30-touchpad.conf"
		run sudo install -Dm644 "$REPO/i3/system/30-touchpad.conf" /etc/X11/xorg.conf.d/30-touchpad.conf
	fi

	# double-click in PCManFM: text and source files open in Zed (else Neovim), folders
	# in PCManFM. Only the first time: later changes are yours (default-apps EDITOR)
	if ! grep -qs '^text/plain=' "$HOME/.config/mimeapps.list"; then
		info "default apps: text files -> Zed (or Neovim), folders -> PCManFM (change: default-apps)"
		run "$REPO/linux/scripts/.local/bin/default-apps" >/dev/null 2>&1 ||
			info "  (no editor installed yet: run default-apps later)"
	fi

	# wallpaper and lock screen picture
	local wp=$HOME/.wallpapers/wallpaper.png f
	if [[ ! -e $wp ]]; then
		for f in /usr/share/backgrounds/sway/*.png /usr/share/backgrounds/*.png /usr/share/backgrounds/*/*.png; do
			[[ -f $f ]] || continue
			info "wallpaper: $f (change: ~/.wallpapers/wallpaper.png)"
			run mkdir -p "$HOME/.wallpapers"
			run cp "$f" "$wp"
			break
		done
	fi
	if [[ -e $wp && ! -e $HOME/.wallpapers/lockscreen.png ]] && { have magick || have convert; }; then
		run "$REPO/linux/scripts/.local/bin/make-lockscreen" >/dev/null 2>&1 || true
	fi
	if have fc-cache && ((!DRY)); then fc-cache >/dev/null 2>&1; fi

	# green folder icons (Papirus) for PCManFM and the GTK file dialogs; change: folder-color
	if [[ ! -e $HOME/.local/share/icons/Papirus-Folders ]] && [[ -d /usr/share/icons/Papirus ]]; then
		info "folder icons: green (folder-color teal / '#5fa86f' / --dark to change)"
		run "$REPO/linux/scripts/.local/bin/folder-color" >/dev/null || warn "folder-color failed"
	fi
}

# Claude / Anthropic only through AmneziaVPN, from the host and from containers: the package
# in install/pkg/amnezia-claude-guard, built here with makepkg (pacman owns its files).
# Offered only where AmneziaVPN is installed: elsewhere it would just cut Claude off.
amnezia_installed() {
	have AmneziaVPN || [[ -d /opt/AmneziaVPN ]] || pacman -Qq 2>/dev/null | grep -qi '^amnezia-*vpn'
}
linux_claude_guard() {
	local d=$REPO/install/pkg/amnezia-claude-guard conf=/etc/amnezia-claude-guard.conf
	local want old tmp ok=y keep=""
	want=$(sed -n 's/^pkgver=//p' "$d/PKGBUILD")-$(sed -n 's/^pkgrel=//p' "$d/PKGBUILD")
	old=$(pacman -Q amnezia-claude-guard 2>/dev/null | awk '{ print $2 }')
	if [[ -n $old ]]; then
		(($(vercmp "$old" "$want") >= 0)) && return 0 # up to date (or newer: left alone)
		info "amnezia-claude-guard $old -> $want"
	else
		if ! amnezia_installed; then
			info "AmneziaVPN not installed: Claude-only-through-the-VPN skipped (install/pkg/amnezia-claude-guard)"
			return 0
		fi
		if ((!YES)) && [[ -t 0 ]]; then
			read -r -p "    Claude / Anthropic only through AmneziaVPN, host + containers (amnezia-claude-guard)? [Y/n] " ok
		fi
		[[ ${ok:-y} == [yY]* ]] || return 0
		info "amnezia-claude-guard $want: Claude only through AmneziaVPN (${d#"$REPO"/})"
	fi
	if ((DRY)); then
		printf '    [dry-run] makepkg -si in a copy of %s, then enable amnezia-claude-guard.service\n' "${d#"$REPO"/}"
		return 0
	fi
	# a settings file from a hand-made install: pacman would refuse to overwrite it; kept
	if [[ -e $conf ]] && ! pacman -Qo "$conf" >/dev/null 2>&1; then
		keep=$conf.before-package
		run sudo mv -f "$conf" "$keep"
	fi
	tmp=$(mktemp -d "${TMPDIR:-/tmp}/claude-guard.XXXXXX")
	cp -a "$d/." "$tmp/"
	if ! (cd "$tmp" && makepkg -si --noconfirm --needed); then
		rm -rf "$tmp"
		[[ -n $keep ]] && run sudo mv -f "$keep" "$conf"
		warn "amnezia-claude-guard: makepkg failed"
		return 0
	fi
	rm -rf "$tmp"
	if [[ -n $keep ]]; then
		run sudo cp -f "$conf" "$conf.pacnew" && run sudo mv -f "$keep" "$conf"
		info "kept your $conf (the package's: $conf.pacnew)"
	fi
	# from 1.x / 2.x the unit moved to /usr/lib/systemd/system: the enable link is stale
	if [[ -n $old ]] && (($(vercmp "$old" 3.0.0) < 0)); then
		run sudo systemctl reenable amnezia-claude-guard.service
	fi
	if ! sudo amnezia-claude-guard check-config; then
		warn "fix $conf (VPN_IFACES), then: sudo systemctl enable --now amnezia-claude-guard"
		return 0
	fi
	if [[ -n $old ]]; then
		run sudo systemctl try-restart amnezia-claude-guard.service
	else
		run sudo systemctl enable --now amnezia-claude-guard.service
	fi
	info "check: sudo amnezia-claude-guard status (docker-firewall status shows it too)"
}

linux_docker() {
	have docker || return 0
	if ! id -nG "$ME" | tr ' ' '\n' | grep -qx docker; then
		info "adding $ME to the docker group (log in again to use it)"
		run sudo usermod -aG docker "$ME" || warn "usermod -aG docker failed"
	fi
	((DESKTOP)) && run "$REPO/linux/scripts/.local/bin/docker-launchers" >/dev/null
	# nftables that keeps Docker's rules, containers that follow AmneziaVPN (docker-firewall)
	if [[ ! -e /etc/systemd/system/docker-vpn-guard.service ]]; then
		local ok=y
		if ((!YES)) && [[ -t 0 ]]; then
			read -r -p "    nftables for Docker + no internet for containers while the VPN is lost (docker-firewall)? [Y/n] " ok
		fi
		if [[ ${ok:-y} == [yY]* ]]; then
			run "$REPO/linux/scripts/.local/bin/docker-firewall" install || warn "docker-firewall install failed"
		fi
	elif ! cmp -s "$REPO/install/system/docker-vpn-guard" /usr/local/bin/docker-vpn-guard; then
		# installed before: only the guard itself is refreshed (no new nftables.conf, no Docker restart)
		info "docker-vpn-guard: newer in the dotfiles"
		run sudo install -m 755 "$REPO/install/system/docker-vpn-guard" /usr/local/bin/docker-vpn-guard &&
			run sudo systemctl try-restart docker-vpn-guard.service || warn "could not update docker-vpn-guard"
	fi

	# weekly image updates
	local units=$HOME/.config/systemd/user
	[[ -e $units/docker-update.timer ]] || return 0
	if systemctl --user show-environment >/dev/null 2>&1; then
		run systemctl --user daemon-reload
		systemctl --user -q is-enabled docker-update.timer 2>/dev/null ||
			{ info "docker-update.timer: weekly Docker image updates"; run systemctl --user enable --now docker-update.timer; }
	elif [[ ! -e $units/timers.target.wants/docker-update.timer ]]; then
		# no user systemd here (arch-chroot): enable it the way systemctl would
		info "docker-update.timer: weekly Docker image updates"
		run mkdir -p "$units/timers.target.wants"
		run ln -sf ../docker-update.timer "$units/timers.target.wants/docker-update.timer"
	fi
}

macos_extras() {
	local opt=""
	has_part desktop && opt="--desktop"
	if has_part defaults && ((LINKS_ONLY)); then
		info "macOS settings: not with --links-only (macos-defaults apply)"
	elif has_part defaults; then
		if ((DRY)); then opt="$opt --dry-run"; fi
		# shellcheck disable=SC2086
		"$REPO/macos/scripts/.local/bin/macos-defaults" apply $opt || warn "macos-defaults: some settings failed"
	elif [[ -f $STATE/macos-defaults.tsv ]]; then
		info "macOS settings are still the dotfiles' ones: macos-defaults restore puts back yours"
	fi
	if has_part desktop; then
		info "start AeroSpace (it starts SketchyBar and the borders): open -a AeroSpace"
		has_part defaults || info "AeroSpace wants: System Settings > Desktop & Dock > \"Displays have separate Spaces\" off, menu bar hidden (or: --with defaults)"
	fi
	if has_part ai; then
		local ai_opt="--yes"
		((LINKS_ONLY)) && ai_opt="$ai_opt --files"
		((DRY)) && ai_opt="$ai_opt --dry-run"
		# --links-only runs after every git pull: refresh the scripts, only where it is installed
		if ((!LINKS_ONLY)) || [[ -e $HOME/.local/bin/localai-darwin.sh ]]; then
			# shellcheck disable=SC2086
			"$REPO/arch-local-ai/install.sh" $ai_opt || warn "local models: $REPO/arch-local-ai/install.sh shows what is wrong"
		fi
		info "Mac Studio: localai studio setup http://MAC-STUDIO-IP:4000   (key there: ./install.sh key laptop-macbook)"
	fi
	if [[ $PROFILE == mac-studio ]]; then
		info "AI server next: git clone git@github.com:darktime78/mac-studio-ai-server.git ~/mac-studio-ai-server"
		info "                cd ~/mac-studio-ai-server && ./install.sh all (power, firewall, Docker, models)"
		if has_part app:docker-desktop || [[ -d /Applications/Docker.app ]]; then
			info "Docker Desktop: open it once, accept the terms, \"Start Docker Desktop when you sign in\" on"
		fi
	fi
}

# ================================================================ main
if ((FONTS_ONLY)); then
	step "Fonts"
	case $OS in
	macos)
		have brew || for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do [[ -x $b ]] && eval "$("$b" shellenv)" && break; done
		fonts_macos
		;;
	arch)
		if fc-list 2>/dev/null | grep -q 'Hack Nerd Font Propo'; then
			info "Hack Nerd Font: installed"
		else
			run sudo pacman -S --needed --noconfirm ttf-hack ttf-hack-nerd && run fc-cache -f
		fi
		;;
	*) fonts_download ;;
	esac
	exit $?
fi

step "Dotfiles: $REPO"
info "system $OS, profile $PROFILE$( ((DRY)) && echo ', dry run')$( ((LINKS_ONLY)) && echo ', links only')"

if ((!LINKS_ONLY)); then
	step "Packages"
	[[ $OS != macos ]] && ((!DRY)) && { sudo -v || die "needs sudo for the packages (or use --links-only)"; }
	"packages_$OS"
	# every profile and part: the font is checked by its files (brew bundle doesn't say
	# when one cask failed; MacPorts has none)
	[[ $OS == macos ]] && fonts_macos
fi

step "Links"
remove_stale
for p in $PKGS; do link_pkg "$p"; done
# macOS desktop left out: its links go (the apps stay installed)
if [[ $OS == macos ]] && ! has_part desktop; then
	n=0
	for p in $MAC_DESKTOP_PKGS; do
		while IFS= read -r src; do
			l=$HOME/${src#"$REPO/$p/"}
			if [[ -L $l ]] && [[ $(abs_target "$l") == "$src" ]]; then run rm -f "$l"; n=$((n + 1)); fi
		done < <(find "$REPO/$p" \( -type f -o -type l \) ! -name '.DS_Store')
	done
	((n)) && info "desktop not chosen: $n of its links removed"
fi
# YubiKey scripts (yubikey/, also its own repository): the one for this system
case $OS in
macos) link_one "$REPO/yubikey/macos/yubikey-setup-mac" .local/bin/yubikey-setup-mac ;;
arch) link_one "$REPO/yubikey/linux/yubikey-setup" .local/bin/yubikey-setup ;;
esac
info "$LINKED new link(s)"

# files that later patches / pulls add get linked by the git hooks in .githooks
# (git am, git pull, branch switch -> tools/relink.sh); an own hooksPath stays
if ((!DRY)) && [[ -d $REPO/.git ]] && [[ -z $(git -C "$REPO" config --get core.hooksPath) ]]; then
	git -C "$REPO" config core.hooksPath .githooks && info "git hooks on: new files get linked after git am / pull"
fi
((DRY)) || { mkdir -p "$STATE"; echo "$REPO" >"$STATE/repo"; } # for a later move of this folder

step "Local files (not in git)"
local_files

if ((!LINKS_ONLY)); then
	step "Shell"
	setup_zsh
fi

if [[ $OS != macos ]]; then
	if ((DESKTOP)); then step "Desktop extras"; linux_extras; fi
	if ((!LINKS_ONLY)); then step "Docker"; linux_docker; fi
	if ((!LINKS_ONLY)) && [[ $OS == arch ]]; then step "Claude through the VPN"; linux_claude_guard; fi
else
	step "macOS"
	macos_extras
fi

step "Done"
case $PROFILE in
wayland) info "log in on tty1 (or choose \"Sway\" at the login screen): sway starts with waybar" ;;
i3) info "log in on tty1 (or choose \"i3\" at the login screen): i3 starts with polybar" ;;
esac
info "keys: $REPO/docs/keys.md"
if ((${#WARNINGS[@]})); then
	printf '\n%sThings to check:%s\n' "$c_y" "$c_0"
	printf '    - %s\n' "${WARNINGS[@]}"
fi
printf '%sok%s\n' "$c_g" "$c_0"
