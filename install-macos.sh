#!/bin/bash
# Local Qwen + OpenCode on an Intel MacBook (i7-10xx, 16 GB, macOS 13 or newer), like on the
# Arch laptop. install.sh starts this one by itself on macOS.
#
#   ./install.sh                 packages (MacPorts), scripts, models, services
#   ./install.sh --dry-run       print what would run
#   ./install.sh --yes           don't ask
#   ./install.sh --no-models     skip the ~9 GB of model downloads
#   ./install.sh --files         only scripts, settings and services (no packages, no models)
#
# Different from Arch: MacPorts instead of pacman (Homebrew builds no Intel packages any more),
# launchd instead of systemd, everything on the CPU (0.5B autocomplete), no claude-local
# container (Docker Desktop cannot pass its Unix socket into a container).
# Runs in macOS' bash 3.2. Re-running is safe: your edited settings stay.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
DRY=0 YES=0 MODELS=1 PACKAGES=1
for a in "$@"; do
  case "$a" in
    --dry-run) DRY=1 ;;
    --yes | -y) YES=1 ;;
    --no-models) MODELS=0 ;;
    --files) MODELS=0 PACKAGES=0 ;;
    --no-driver | --zram | --docker) echo "($a: only on Arch, skipped)" ;;
    -h | --help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option $a (see --help)" >&2; exit 2 ;;
  esac
done
info() { printf '==> %s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }
run() { printf '+ %s\n' "$*"; [ "$DRY" = 1 ] || "$@"; }

# ------------------------------------------------------------------ 1. this Mac
[ "$(uname -s)" = Darwin ] || die "this one is for macOS (Arch: ./install.sh)"
[ "$(id -u)" -ne 0 ] || die "run as your normal user, not with sudo"
ver="$(sw_vers -productVersion)"
[ "${ver%%.*}" -ge 13 ] || die "macOS 13 or newer (this is $ver)"
[ "$(uname -m)" = x86_64 ] || die "this is for Intel Macs. Apple silicon: github.com/darktime78/mac-studio-ai-server"
info "macOS $ver, $(sysctl -n machdep.cpu.brand_string), $(($(sysctl -n hw.memsize) / 1073741824)) GB"

# ------------------------------------------------------------------ 2. packages
PATH="/opt/local/bin:/opt/local/sbin:$PATH"
STATE="$HOME/.local/share/localai"
if [ "$PACKAGES" = 1 ]; then
  command -v port >/dev/null 2>&1 || die "install MacPorts first (~/.dotfiles/install.sh does it): https://www.macports.org/install.php"
  info "packages (MacPorts)"
  # bash 5 and GNU tools: the scripts are the same as on Arch
  run sudo port -N install bash coreutils findutils gsed gawk grep jq fzf || die "port install failed (first: sudo port selfupdate)"
  # llama.cpp for exactly this CPU (AVX-512), built here in ~15 minutes. Without Metal: its Intel
  # graphics path is slower than the CPU and has given wrong output.
  if ! { run sudo port -N install ggml -metal +native && run sudo port -N install llama.cpp -metal +native; }; then
    warn "building llama.cpp for this CPU failed: taking the general build (slower, no AVX-512)"
    run sudo port -N install llama.cpp || die "llama.cpp did not install: sudo port -v install llama.cpp shows why"
  fi
  run sudo port -N install opencode || warn "OpenCode: curl -fsSL https://opencode.ai/v2/install | bash"
fi

# ------------------------------------------------------------------ 3. files
info "scripts and settings"
stamp="$(date +%Y%m%d-%H%M%S)"
put() { # put MODE FROM TO
  [ "$DRY" = 1 ] && { printf '+ install %s\n' "$3"; return 0; }
  mkdir -p "$(dirname "$3")"
  install -m "$1" "$2" "$3"
}
for f in localai localai-fim localai-router localai-studio localai-lib.sh localai-darwin.sh localai-models cpp-report dupes-report; do
  put 755 "$here/bin/$f" "$HOME/.local/bin/$f"
done
conf="$HOME/.config/localai/localai.conf"
if [ -e "$conf" ]; then
  echo "    keeping $conf"
elif [ "$DRY" = 1 ]; then
  echo "+ write $conf"
else
  mkdir -p "$(dirname "$conf")"
  # no graphics card for models here: the small autocomplete model, on two CPU threads
  sed -e 's|^FIM_MODEL=.*|FIM_MODEL="qwen2.5-coder-0.5b-q8_0.gguf"   # the 1.5B is too slow on the CPU|' \
    -e 's|^FIM_DEVICE=.*|FIM_DEVICE="none"     # Intel MacBook: everything runs on the CPU|' "$here/config/localai.conf" >"$conf"
  printf '\n# models `localai pull` downloads (macOS: no 1.5B autocomplete)\nPULL_ROLES="fim_cpu agent chat"\n' >>"$conf"
fi
put 644 "$here/config/models.ini.in" "$HOME/.config/localai/models.ini.in"
samp="$HOME/.config/localai/sampling.conf"
if [ -e "$samp" ] && ! cmp -s "$samp" "$here/config/sampling.conf"; then
  echo "    keeping $samp (new defaults: $here/config/sampling.conf)"
else
  put 644 "$here/config/sampling.conf" "$samp"
fi
oc="$HOME/.config/opencode/opencode.jsonc"
if [ -e "$oc" ] && ! grep -q 'localai-router' "$oc"; then
  run cp -p "$oc" "$oc.bak.$stamp"
fi
if [ -e "$oc" ] && grep -q 'localai-router' "$oc"; then
  echo "    keeping $oc"
else
  put 644 "$here/opencode/opencode.jsonc" "$oc"
fi
for f in "$here"/opencode/commands/*.md; do put 644 "$f" "$HOME/.config/opencode/commands/$(basename "$f")"; done
put 755 "$here/uninstall-macos.sh" "$STATE/uninstall.sh"
if [ "$DRY" = 0 ]; then
  mkdir -p "$STATE/models" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs/localai"
  for n in router fim studio; do
    sed -e "s|@NAME@|$n|g" -e "s|@HOME@|$HOME|g" "$here/launchd/localai.plist.in" >"$HOME/Library/LaunchAgents/com.localai.$n.plist"
  done
fi

# ------------------------------------------------------------------ 4. models, services
[ "$DRY" = 1 ] && { info "dry run: nothing changed"; exit 0; }
if [ ! -x /opt/local/bin/bash ]; then
  warn "bash from MacPorts is missing, services not started: ./install.sh"
  exit 0
fi
if [ "$MODELS" = 1 ]; then
  info "models (~9 GB: 0.5B autocomplete, 4B agent, 9B chat)"
  "$HOME/.local/bin/localai" pull
fi
"$HOME/.local/bin/localai" studio sync || true
start=y
if [ "$YES" = 0 ] && [ -t 0 ]; then
  read -r -p "Start the local AI servers now (they also start at login)? [Y/n] " start
fi
case "$start" in
  n* | N*) ;;
  *)
    for n in router fim; do launchctl enable "gui/$(id -u)/com.localai.$n"; done
    # the way to the Mac Studio starts at login only after `localai studio setup`
    grep -q '^STUDIO_ENABLED="\{0,1\}1' "$conf" || launchctl disable "gui/$(id -u)/com.localai.studio"
    "$HOME/.local/bin/localai" restart
    ;;
esac
cat <<'TXT'

  localai status        what is running, memory
  localai doctor        is the CPU build a fast one, live autocomplete test
  localai start battery agents only, no autocomplete (saves the battery)
  localai studio setup http://MAC-STUDIO-IP:4000     agents on the Mac Studio, this MacBook when it is away
  opencode              agent in a terminal; in Neovim: <leader>ot
  localai uninstall     remove all of this again
TXT
