#!/usr/bin/env bash
# Remove what install.sh set up.   (also: localai uninstall …)
#
#   uninstall.sh              ask about each part
#   uninstall.sh --dry-run    print what would be removed
#   uninstall.sh --yes        remove scripts, services and unchanged configs without asking;
#                             keep models, edited files and the Docker image/volume
#   uninstall.sh --purge      remove everything, including the ~11 GB of models, your edited
#                             settings and the claude-local image and volume
#   uninstall.sh --packages   also remove the packages install.sh installed (asks first)
#
# Never touched automatically: the NVIDIA driver, zram, docker group membership, the Neovim
# config and AGENTS.md files in your projects. The summary at the end says how to undo those.
set -uo pipefail

DRY=0 YES=0 PURGE=0 PKGS=0
for a in "$@"; do
  case "$a" in
    --dry-run) DRY=1 ;;
    --yes | -y) YES=1 ;;
    --purge) PURGE=1 YES=1 ;;
    --packages) PKGS=1 ;;
    -h | --help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option $a (see --help)" >&2; exit 2 ;;
  esac
done

if [ -t 1 ]; then C_OK=$'\e[32m' C_WARN=$'\e[33m' C_DIM=$'\e[2m' C_OFF=$'\e[0m'; else C_OK='' C_WARN='' C_DIM='' C_OFF=''; fi
info() { printf '%s==>%s %s\n' "$C_OK" "$C_OFF" "$*"; }
warn() { printf '%swarning:%s %s\n' "$C_WARN" "$C_OFF" "$*"; }
dim() { printf '%s%s%s\n' "$C_DIM" "$*" "$C_OFF"; }
run() {
  printf '%s+ %s%s\n' "$C_DIM" "$*" "$C_OFF"
  [ "$DRY" = 1 ] || "$@"
}
# ask QUESTION DEFAULT(y|n): --purge answers yes; --yes answers DEFAULT; otherwise ask
ask() {
  [ "$PURGE" = 1 ] && return 0
  if [ "$YES" = 1 ] || [ ! -t 0 ]; then [ "$2" = y ]; return; fi
  local r hint="[y/N]"
  [ "$2" = y ] && hint="[Y/n]"
  read -r -p "$1 $hint " r
  [ -z "$r" ] && r="$2"
  [[ "$r" =~ ^[Yy] ]]
}

[ "$(id -u)" -ne 0 ] || { echo "run as your normal user, not root" >&2; exit 1; }

STATE="$HOME/.local/share/localai"
CONF="$HOME/.config/localai/localai.conf"
MODELS_DIR="$STATE/models"
# the user may have moved the models: read MODELS_DIR from the settings without running them
if [ -r "$CONF" ]; then
  m="$(sed -n 's/^MODELS_DIR="\{0,1\}\([^"]*\)"\{0,1\}.*/\1/p' "$CONF" | tail -n 1)"
  m="${m/\$HOME/$HOME}"
  [ -n "$m" ] && MODELS_DIR="$m"
fi
UNITS=(localai-router.service localai-fim.service localai-sock.service localai-ctl.service localai-studio.service)
IMAGE="localai/claude-code-offline"
VOLUME="claude-local-config"

# files install.sh places (used when there is no manifest, i.e. installs before it existed)
known_files() {
  local f
  for f in localai localai-fim localai-router localai-sock localai-ctl localai-studio localai-lib.sh localai-models cpp-report dupes-report claude-local; do
    echo "$HOME/.local/bin/$f"
  done
  for f in "${UNITS[@]}"; do echo "$HOME/.config/systemd/user/$f"; done
  echo "$HOME/.config/localai/localai.conf"
  echo "$HOME/.config/localai/models.ini.in"
  echo "$HOME/.config/localai/sampling.conf"
  echo "$HOME/.config/localai/studio.key"
  for f in Dockerfile entrypoint.sh offline.cmake settings.json claude.json cpp-report; do
    echo "$STATE/docker/$f"
  done
  echo "$HOME/.config/opencode/opencode.jsonc"
  for f in test build cover review dupes; do echo "$HOME/.config/opencode/commands/$f.md"; done
}

removed=0 kept=()

# ------------------------------------------------------------------ 1. services
info "stopping the local AI services"
for u in "${UNITS[@]}"; do
  if systemctl --user cat "$u" >/dev/null 2>&1; then
    run systemctl --user disable --now "$u" >/dev/null 2>&1 || true
  fi
done
if command -v docker >/dev/null 2>&1; then
  ids="$(docker ps -q --filter name=claude-local- 2>/dev/null || true)"
  if [ -n "$ids" ]; then
    # shellcheck disable=SC2086
    run docker stop $ids >/dev/null
  fi
fi

# ------------------------------------------------------------------ 2. files
info "removing scripts and configs"
manifest="$STATE/manifest.sha256"
declare -A want_sum=()
if [ -f "$manifest" ]; then
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    want_sum["${line#*  }"]="${line%%  *}"
  done <"$manifest"
else
  dim "no manifest (older install): using the list of files install.sh places"
fi
# files an older install.sh placed but didn't record (e.g. a localai.conf kept across updates)
while IFS= read -r f; do
  [ -n "${want_sum[$f]+x}" ] || want_sum["$f"]=""
done < <(known_files)

is_settings() { case "$1" in "$HOME/.config/localai/"*) return 0 ;; esac; return 1; }

oc="$HOME/.config/opencode/opencode.jsonc"
oc_gone=0
del() {
  run rm -f "$1" && removed=$((removed + 1))
  [ "$1" = "$oc" ] && oc_gone=1
  return 0
}
mapfile -t files < <(printf '%s\n' "${!want_sum[@]}" | sort)
for f in "${files[@]}"; do
  [ -n "$f" ] && [ -e "$f" ] || continue
  expected="${want_sum[$f]}"
  if [ -n "$expected" ] && [ "$(sha256sum "$f" | cut -d' ' -f1)" = "$expected" ]; then
    del "$f"
  elif [ -z "$expected" ] && ! is_settings "$f"; then
    # no checksum to compare against: scripts and units are ours by name
    del "$f"
  elif ask "Changed since install: ${f/#$HOME/\~} — delete it?" n; then
    del "$f"
  else
    kept+=("$f")
  fi
done
run systemctl --user daemon-reload >/dev/null 2>&1 || true
for u in "${UNITS[@]}"; do systemctl --user reset-failed "$u" >/dev/null 2>&1 || true; done
info "removed $removed file(s)"

# OpenCode: put back the config that install.sh backed up
if [ "$oc_gone" = 1 ] && { [ ! -e "$oc" ] || [ "$DRY" = 1 ]; }; then
  last=""
  if [ -f "$STATE/backups.txt" ]; then
    last="$(awk -F'\t' -v p="$oc" '$1 == p {b = $2} END {print b}' "$STATE/backups.txt")"
  fi
  [ -n "$last" ] || last="$(ls -1t "$oc".bak.* 2>/dev/null | head -n 1)"
  if [ -n "$last" ] && [ -e "$last" ]; then
    if ask "Restore your previous OpenCode config from ${last/#$HOME/\~}?" y; then
      run mv "$last" "$oc"
      # it's yours again: forget it, so a later --purge doesn't treat it as ours
      if [ "$DRY" = 0 ] && [ -f "$manifest" ]; then
        awk -v p="$oc" '{q = $0; sub(/^[0-9a-f]+  /, "", q); if (q != p) print}' "$manifest" >"$manifest.tmp" &&
          mv "$manifest.tmp" "$manifest"
      fi
    fi
  fi
fi

# ------------------------------------------------------------------ 3. models
if [ -d "$MODELS_DIR" ] && [ -n "$(ls -A "$MODELS_DIR" 2>/dev/null)" ]; then
  size="$(du -sh "$MODELS_DIR" 2>/dev/null | cut -f1)"
  if ask "Delete the downloaded models ($size in ${MODELS_DIR/#$HOME/\~})?" n; then
    run rm -rf "$MODELS_DIR"
  else
    kept+=("$MODELS_DIR ($size of models)")
  fi
fi

# ------------------------------------------------------------------ 4. claude-local image and volume
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  if docker image inspect "$IMAGE" >/dev/null 2>&1 && ask "Delete the Docker image $IMAGE?" n; then
    run docker image rm "$IMAGE" >/dev/null
  elif docker image inspect "$IMAGE" >/dev/null 2>&1; then
    kept+=("Docker image $IMAGE")
  fi
  if docker volume inspect "$VOLUME" >/dev/null 2>&1; then
    if ask "Delete the Docker volume $VOLUME (Claude Code settings and sessions)?" n; then
      run docker volume rm "$VOLUME" >/dev/null
    else
      kept+=("Docker volume $VOLUME")
    fi
  fi
fi

# ------------------------------------------------------------------ 5. packages (opt-in)
if [ "$PKGS" = 1 ]; then
  info "packages installed by install.sh"
  if [ -f "$STATE/packages.txt" ]; then
    mapfile -t pk < <(sort -u "$STATE/packages.txt")
    rm_list=()
    for p in "${pk[@]}"; do
      pacman -Qq "$p" >/dev/null 2>&1 || continue
      # DKMS rebuilds the NVIDIA module against the kernel headers: keep them while it's installed
      if [[ "$p" == *-headers ]] && pacman -Qq nvidia-580xx-dkms >/dev/null 2>&1; then continue; fi
      rm_list+=("$p")
    done
    if [ ${#rm_list[@]} -eq 0 ]; then
      dim "nothing left to remove"
    else
      echo "  ${rm_list[*]}"
      # removing packages is never implied by --yes / --purge
      r=n
      if [ "$DRY" = 1 ]; then r=y; else read -r -p "Remove these packages with pacman -Rns? [y/N] " r </dev/tty || r=n; fi
      if [[ "$r" =~ ^[Yy] ]]; then
        run sudo pacman -Rns "${rm_list[@]}" ||
          warn "pacman refused (some are needed by other packages); remove them one by one"
      fi
    fi
  else
    warn "no record of installed packages (install predates it); nothing removed"
  fi
fi

# ------------------------------------------------------------------ 6. leftovers
for d in "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/localai" "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/localai-sock" \
  "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/localai-ctl"; do
  [ -e "$d" ] && run rm -rf "$d"
done
# records last, so a cancelled run can be repeated; then empty folders
if [ ${#kept[@]} -eq 0 ] || [ "$PURGE" = 1 ]; then
  for f in manifest.sha256 driver.txt system.txt backups.txt; do
    [ -e "$STATE/$f" ] && run rm -f "$STATE/$f"
  done
  # keep the package list (and this script) until packages were dealt with, so
  # "uninstall.sh --packages" still works later
  if [ "$PKGS" = 1 ] || [ ! -e "$STATE/packages.txt" ]; then
    [ -e "$STATE/packages.txt" ] && run rm -f "$STATE/packages.txt"
    [ -e "$STATE/uninstall.sh" ] && run rm -f "$STATE/uninstall.sh"
  fi
fi
for d in "$STATE/docker" "$STATE" "$HOME/.config/localai" "$HOME/.config/opencode/commands"; do
  [ -d "$d" ] && [ -z "$(ls -A "$d" 2>/dev/null)" ] && run rmdir "$d"
done

echo
info "done"
if [ ${#kept[@]} -gt 0 ]; then
  echo "Kept:"
  printf '  %s\n' "${kept[@]/#$HOME/\~}"
  echo "  (run again with --purge to remove these too)"
fi

echo
echo "Not changed (undo by hand if you want):"
if pacman -Qq nvidia-580xx-dkms >/dev/null 2>&1; then
  echo "  NVIDIA 580xx driver: keep it unless you want no NVIDIA driver at all. To remove:"
  echo "      sudo pacman -Rns nvidia-580xx-dkms nvidia-580xx-utils nvidia-prime && reboot"
fi
if [ -e /etc/systemd/zram-generator.conf ] && grep -qx zram "$STATE/system.txt" 2>/dev/null; then
  echo "  zram swap:  sudo rm /etc/systemd/zram-generator.conf && sudo systemctl stop systemd-zram-setup@zram0"
fi
if id -nG 2>/dev/null | grep -qw docker; then
  echo "  docker group:  sudo gpasswd -d ${USER:-$(id -un)} docker"
fi
if [ "$PKGS" = 0 ] && [ -e "$STATE/packages.txt" ]; then
  echo "  packages install.sh added (llama-cpp, ggml-vulkan, opencode, …):"
  echo "      bash ${STATE/#$HOME/\~}/uninstall.sh --packages"
fi
echo "  Neovim: the local-AI plugin just shows 'fim○ qwen○'. Remove lua/plugins/local-ai.lua or set"
echo "          vim.g.localai_fim = false in lua/config/options.lua"
echo "  AGENTS.md files you copied into projects"
