#!/usr/bin/env bash
# Local Qwen + OpenCode + Neovim on Arch Linux
# Tuned for: Intel i7-1065G7 (4C/8T, Iris Plus iGPU), 16 GB RAM, NVIDIA MX350 2 GB (Pascal)
#
#   ./install.sh                 everything, asking before system changes
#   ./install.sh --dry-run       print what would run
#   ./install.sh --yes           don't ask
#   ./install.sh --no-driver     leave the NVIDIA driver alone
#   ./install.sh --no-models     skip the ~11 GB of model downloads
#   ./install.sh --zram          also set up compressed swap in RAM (zram, half of RAM)
#   ./install.sh --docker        also install Docker and build the offline Claude Code image
#
# Run as your normal user (it uses sudo for packages). Re-running is safe.
set -euo pipefail

# an Intel MacBook: the macOS installer (same options)
if [ "$(uname -s)" = Darwin ]; then exec /bin/bash "$(dirname "$0")/install-macos.sh" "$@"; fi

here="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
# shellcheck source=bin/localai-lib.sh
. "$here/bin/localai-lib.sh"

DRY=0 YES=0 DRIVER=1 MODELS=1 ZRAM=0 DOCKER=0
for a in "$@"; do
  case "$a" in
    --dry-run) DRY=1 ;;
    --yes | -y) YES=1 ;;
    --no-driver) DRIVER=0 ;;
    --no-models) MODELS=0 ;;
    --zram) ZRAM=1 ;;
    --docker) DOCKER=1 ;;
    -h | --help) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown option $a (see --help)" ;;
  esac
done

run() {
  printf '%s+ %s%s\n' "$_c_dim" "$*" "$_c_off" >&2
  [ "$DRY" = 1 ] || "$@"
}
ask() { # ask "question" -> 0 for yes
  [ "$YES" = 1 ] && return 0
  [ "$DRY" = 1 ] && return 0
  local r
  read -r -p "$1 [y/N] " r
  [[ "$r" =~ ^[Yy] ]]
}

# Records for uninstall.sh: files placed (with checksums), packages installed, backups made
STATE="$HOME/.local/share/localai"
INSTALLED=()
note() { # note FILE LINE... : append lines to a record in $STATE
  local f="$1"
  shift
  [ "$DRY" = 1 ] && return 0
  mkdir -p "$STATE"
  printf '%s\n' "$@" >>"$STATE/$f"
}
put() { # put MODE SRC DEST : install a file and remember it for uninstall
  run install -m "$1" "$2" "$3"
  INSTALLED+=("$3")
}

[ "$(id -u)" -ne 0 ] || die "run as your normal user, not root (sudo is used where needed)"
command -v pacman >/dev/null || die "this script is for Arch Linux (pacman not found)"

# ------------------------------------------------------------------ 0. hardware check
info "hardware"
cpu="$(sed -n 's/^model name[[:space:]]*: //p' /proc/cpuinfo | head -n1)"
mem_gb="$(awk '/MemTotal/ {printf "%.0f", $2/1024/1024}' /proc/meminfo)"
echo "  CPU: ${cpu:-unknown}  ($(nproc) threads)"
echo "  RAM: ${mem_gb} GB"
gpus="$(lspci -nn 2>/dev/null | grep -Ei 'vga|3d|display' || true)"
printf '%s\n' "${gpus:-  (lspci not available)}" | sed 's/^/  /'
has_nvidia=0
if printf '%s' "$gpus" | grep -qi nvidia; then has_nvidia=1; fi
grep -q avx512_vnni /proc/cpuinfo && echo "  AVX-512 VNNI: yes (llama.cpp CPU kernels use it)"
[ "${mem_gb:-0}" -ge 15 ] || warn "less than 16 GB RAM: use only the 4B model (set CHAT_MODEL to the 4B file)"

# ------------------------------------------------------------------ 1. packages
info "packages"
pkgs=(
  base-devel git curl jq ripgrep fd unzip
  llama-cpp ggml-vulkan                  # llama-server / llama-bench + Vulkan backend (ggml split package)
  vulkan-icd-loader vulkan-intel vulkan-tools  # Vulkan for the Iris Plus iGPU, vulkaninfo
  opencode                               # OpenCode CLI/TUI (official repo)
  neovim nodejs npm                      # Neovim; node for Mason-installed tools
  cmake ninja gdb clang gcovr            # C++ toolchain used by the nvim-cpp config
  socat                                  # socket bridges: offline Claude Code, nvim-cpp container
  fclones                                # duplicate file finder (dupes-report, OpenCode /dupes)
  python fzf                             # localai model: read GGUF files, pick from lists
)
[ "$DOCKER" = 1 ] && pkgs+=(docker docker-buildx)
# headers for every installed kernel (DKMS builds the NVIDIA module against them)
for pb in /usr/lib/modules/*/pkgbase; do
  [ -r "$pb" ] && pkgs+=("$(cat "$pb")-headers")
done
missing=() unknown=()
for p in "${pkgs[@]}"; do
  pacman -Qq "$p" >/dev/null 2>&1 && continue
  if pacman -Si "$p" >/dev/null 2>&1; then missing+=("$p"); else unknown+=("$p"); fi
done
[ ${#unknown[@]} -eq 0 ] || warn "not in the official repos (try the AUR): ${unknown[*]}"
if [ ${#missing[@]} -gt 0 ]; then
  echo "  to install: ${missing[*]}"
  if ask "Install these packages with pacman?"; then
    if run sudo pacman -S --needed "${missing[@]}"; then
      note packages.txt "${missing[@]}"
    else
      warn "pacman failed; later steps may fail"
    fi
  else
    warn "skipped packages; later steps may fail"
  fi
else
  dim "all packages present"
fi

# ------------------------------------------------------------------ 2. NVIDIA legacy driver (Pascal)
aur_helper() { command -v paru || command -v yay || true; }
if [ "$DRIVER" = 1 ] && [ "$has_nvidia" = 1 ]; then
  info "NVIDIA driver (MX350 = Pascal: needs the 580xx legacy branch from the AUR)"
  if pacman -Qq nvidia-580xx-dkms >/dev/null 2>&1; then
    dim "nvidia-580xx-dkms already installed"
  else
    helper="$(aur_helper)"
    if [ -z "$helper" ]; then
      warn "no AUR helper (paru or yay) found. Install one, then re-run this script:"
      echo "    git clone https://aur.archlinux.org/paru-bin.git && cd paru-bin && makepkg -si"
    else
      # kernel-module packages of the 590+ branch can't drive Pascal and must go first
      mods=()
      # opencl-nvidia of the 590 branch pins nvidia-utils=590 and would block the swap (llama.cpp uses Vulkan)
      for p in nvidia nvidia-open nvidia-dkms nvidia-open-dkms nvidia-lts nvidia-lts-open opencl-nvidia lib32-opencl-nvidia; do
        pacman -Qq "$p" >/dev/null 2>&1 && mods+=("$p")
      done
      want=(nvidia-580xx-dkms nvidia-580xx-utils nvidia-prime)
      if grep -q '^\[multilib\]' /etc/pacman.conf 2>/dev/null; then want+=(lib32-nvidia-580xx-utils); fi
      echo "  remove: ${mods[*]:-(nothing)}"
      echo "  install (AUR via $(basename "$helper")): ${want[*]}"
      echo "  nvidia-utils / opencl-nvidia from the 590 branch will be replaced when asked."
      if ask "Switch to the NVIDIA 580xx legacy driver now? (reboot needed afterwards)"; then
        [ ${#mods[@]} -eq 0 ] || run sudo pacman -Rdd --noconfirm "${mods[@]}"
        if run "$helper" -S --needed "${want[@]}"; then
          note driver.txt "removed: ${mods[*]:-}" "installed: ${want[*]}"
        else
          warn "driver install failed; autocomplete will use the CPU"
        fi
        NEED_REBOOT=1
      else
        warn "kept the current driver; autocomplete will run on the CPU"
      fi
    fi
  fi
elif [ "$has_nvidia" = 0 ]; then
  dim "no NVIDIA GPU found: autocomplete will use the CPU (or set FIM_DEVICE=intel)"
fi

# ------------------------------------------------------------------ 3. zram (optional)
if [ "$ZRAM" = 1 ]; then
  info "zram"
  if [ -e /etc/systemd/zram-generator.conf ]; then
    dim "/etc/systemd/zram-generator.conf exists, leaving it"
  elif ask "Create zram swap (half of RAM, zstd)?"; then
    pacman -Qq zram-generator >/dev/null 2>&1 || run sudo pacman -S --needed zram-generator
    if [ "$DRY" = 0 ]; then
      printf '[zram0]\nzram-size = ram / 2\ncompression-algorithm = zstd\n' |
        sudo tee /etc/systemd/zram-generator.conf >/dev/null
    else
      dim "+ write /etc/systemd/zram-generator.conf"
    fi
    run sudo systemctl daemon-reload
    run sudo systemctl start systemd-zram-setup@zram0.service
    note system.txt zram
  fi
fi

# ------------------------------------------------------------------ 4. files
info "installing scripts and configs"
backup() {
  [ -e "$1" ] && [ ! -L "$1" ] || return 0
  local b
  b="$1.bak.$(date +%Y%m%d-%H%M%S)"
  run cp -a "$1" "$b" && note backups.txt "$1	$b"
  return 0
}

run mkdir -p "$HOME/.local/bin" "$HOME/.config/localai" "$HOME/.config/systemd/user" \
  "$HOME/.config/opencode/commands" "$HOME/.local/share/localai/models"
for f in localai localai-fim localai-router localai-sock localai-ctl localai-studio localai-lib.sh localai-models cpp-report dupes-report claude-local; do
  put 755 "$here/bin/$f" "$HOME/.local/bin/$f"
done
# user config: keep existing edits; the template is always refreshed
if [ -e "$HOME/.config/localai/localai.conf" ]; then
  dim "keeping ~/.config/localai/localai.conf (new defaults: $here/config/localai.conf)"
  # older versions wrote *_NGL=99, which disables llama.cpp's fit-to-VRAM; switch to auto
  if grep -qE '^(AGENT|CHAT|CODE|FIM)_NGL=99' "$HOME/.config/localai/localai.conf"; then
    run sed -i -E 's/^(AGENT|CHAT|CODE|FIM)_NGL=99.*/\1_NGL="auto"/' "$HOME/.config/localai/localai.conf"
  fi
else
  put 644 "$here/config/localai.conf" "$HOME/.config/localai/localai.conf"
fi
put 644 "$here/config/models.ini.in" "$HOME/.config/localai/models.ini.in"
# sampling per model family: refreshed unless you edited it since the last install
samp="$HOME/.config/localai/sampling.conf"
if [ -e "$samp" ] && ! cmp -s "$samp" "$here/config/sampling.conf" &&
  ! grep -qxF "$(sha256sum "$samp" 2>/dev/null | cut -d' ' -f1)  $samp" "$STATE/manifest.sha256" 2>/dev/null; then
  dim "keeping your edited ~/.config/localai/sampling.conf (new defaults: $here/config/sampling.conf)"
else
  put 644 "$here/config/sampling.conf" "$samp"
fi
if [ -e "$HOME/.config/localai/localai.conf" ] && ! grep -q '^CODE_MODEL=' "$HOME/.config/localai/localai.conf"; then
  warn "your localai.conf predates the Claude Code preset; appending CODE_* and LLM_SOCKET defaults"
  [ "$DRY" = 1 ] || sed -n '/^# Claude Code in the offline Docker container/,/^LLM_SOCKET=/p' \
    "$here/config/localai.conf" >>"$HOME/.config/localai/localai.conf"
fi
# Docker build context for the offline Claude Code image
run mkdir -p "$HOME/.local/share/localai/docker"
for f in "$here"/docker/*; do
  put 644 "$f" "$HOME/.local/share/localai/docker/$(basename "$f")"
done
for f in "$here"/systemd/*.service; do
  put 644 "$f" "$HOME/.config/systemd/user/$(basename "$f")"
done

oc="$HOME/.config/opencode/opencode.jsonc"
if [ -e "$oc" ] || [ -e "$HOME/.config/opencode/opencode.json" ]; then
  backup "$oc"
  backup "$HOME/.config/opencode/opencode.json"
  [ -e "$HOME/.config/opencode/opencode.json" ] &&
    warn "you also have opencode.json; merge it into opencode.jsonc or remove it (backup kept)"
fi
# MCP servers you added (opencode mcp add --global) move over to the fresh file
oc_old=""
if [ "$DRY" = 0 ] && [ -f "$oc" ]; then oc_old="$(mktemp)"; cat "$oc" >"$oc_old"; fi
put 644 "$here/opencode/opencode.jsonc" "$oc"
if [ -n "$oc_old" ]; then
  python3 "$here/opencode/keep-mcp.py" "$oc_old" "$oc" || warn "your MCP servers were not carried over: they are in the backup of $oc"
  rm -f "$oc_old"
fi
for f in "$here"/opencode/commands/*.md; do
  put 644 "$f" "$HOME/.config/opencode/commands/$(basename "$f")"
done
# the fresh opencode.jsonc points at the local router; with the Mac Studio on, point it back
if [ "$DRY" = 0 ] && grep -q '^STUDIO_ENABLED="\{0,1\}1' "$HOME/.config/localai/localai.conf" 2>/dev/null; then
  "$HOME/.local/bin/localai" studio sync || warn "could not point OpenCode at localai-studio: localai studio on"
fi
run install -m 755 "$here/uninstall.sh" "$STATE/uninstall.sh"

# manifest: "<sha256>  <path>" of everything placed; entries from earlier runs are kept
# for files this run didn't touch (e.g. your edited localai.conf)
if [ "$DRY" = 0 ] && [ ${#INSTALLED[@]} -gt 0 ]; then
  manifest="$STATE/manifest.sha256"
  new="$(sha256sum "${INSTALLED[@]}")"
  {
    [ -f "$manifest" ] && printf '%s\n' "$new" | awk 'NR==FNR {sub(/^[0-9a-f]+  /, ""); seen[$0]=1; next}
      {p=$0; sub(/^[0-9a-f]+  /, "", p); if (!(p in seen)) print}' - "$manifest"
    printf '%s\n' "$new"
  } >"$manifest.tmp" && mv "$manifest.tmp" "$manifest"
fi
dim "project template for agents: $here/opencode/AGENTS.md (copy into a repo root)"

case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) warn "~/.local/bin is not in PATH. Add to your shell rc:  export PATH=\"\$HOME/.local/bin:\$PATH\"" ;;
esac

# ------------------------------------------------------------------ 5. models
if [ "$MODELS" = 1 ]; then
  info "models (~11 GB: 1.5B autocomplete, 0.5B CPU fallback, 4B agent, 9B chat)"
  if [ "$DRY" = 1 ]; then
    dim "+ localai pull"
  else
    LOCALAI_CONF="$HOME/.config/localai/localai.conf" "$HOME/.local/bin/localai" pull
  fi
fi

# ------------------------------------------------------------------ 6. services
info "services"
run systemctl --user daemon-reload
if ask "Enable and start the local AI servers now (they also start at login)?"; then
  run systemctl --user enable --now localai-router.service localai-fim.service localai-sock.service \
    localai-ctl.service
fi

# ------------------------------------------------------------------ 7. offline Claude Code (optional)
if [ "$DOCKER" = 1 ]; then
  info "offline Claude Code container"
  run sudo systemctl enable --now docker.service
  if ! id -nG | grep -qw docker; then
    warn "adding ${USER:-$(id -un)} to the docker group (log out and back in for it to apply)"
    run sudo usermod -aG docker "${USER:-$(id -un)}" && note system.txt docker-group
  fi
  if ask "Build the image now (downloads Arch packages, googletest and Claude Code once)?"; then
    if id -nG | grep -qw docker; then
      run "$HOME/.local/bin/claude-local" build
    else
      # This shell doesn't have the new docker group yet (it applies at the next login).
      # sudo -u looks your groups up again, so docker is included, and keeps your own
      # primary group, which the image user copies. (`sg` would do this, but Arch's
      # shadow package doesn't include it.)
      run sudo -u "${USER:-$(id -un)}" "$HOME/.local/bin/claude-local" build
    fi || warn "build failed; run 'claude-local build' (after logging out and back in)"
  fi
fi

echo
info "done"
cat <<EOF
  localai status        what is running, memory, GPU
  localai bench         CPU vs iGPU vs MX350 speed for the agent model
  localai chat          browser chat  (http://127.0.0.1:8080)
  opencode              agent in a terminal; in Neovim: <leader>ot
  localai studio setup http://MAC-IP:4000   agents on the Mac Studio, this laptop when it is away
  claude-local          Claude Code on the local model in a container with no network
  (nvim-cpp container)  localai works inside it too, through localai-ctl.service
  localai uninstall     remove all of this again (asks before deleting models or your edits)
EOF
if [ "${NEED_REBOOT:-0}" = 1 ]; then
  warn "reboot to load the NVIDIA 580xx driver. Until then autocomplete runs on the CPU."
fi
