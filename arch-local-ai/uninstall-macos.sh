#!/bin/bash
# Remove what install-macos.sh set up.   (also: localai uninstall …)
#   --dry-run  only print    --yes  keep models and settings, ask nothing    --purge  everything
set -uo pipefail
DRY=0 YES=0 PURGE=0
for a in "$@"; do
  case "$a" in
    --dry-run) DRY=1 ;;
    --yes | -y) YES=1 ;;
    --purge) PURGE=1 ;;
    *) sed -n '2,3p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
  esac
done
run() { printf '+ %s\n' "$*"; [ "$DRY" = 1 ] || "$@"; }
ask() {
  [ "$PURGE" = 1 ] && return 0
  { [ "$YES" = 1 ] || [ ! -t 0 ]; } && return 1
  local r
  read -r -p "$1 [y/N] " r
  case "$r" in y* | Y*) return 0 ;; *) return 1 ;; esac
}
STATE="$HOME/.local/share/localai"
for n in studio fim router; do
  launchctl print "gui/$(id -u)/com.localai.$n" >/dev/null 2>&1 && run launchctl bootout "gui/$(id -u)/com.localai.$n"
  [ -f "$HOME/Library/LaunchAgents/com.localai.$n.plist" ] && run rm -f "$HOME/Library/LaunchAgents/com.localai.$n.plist"
done
for f in localai localai-fim localai-router localai-studio localai-lib.sh localai-darwin.sh localai-models cpp-report dupes-report; do
  [ -e "$HOME/.local/bin/$f" ] && run rm -f "$HOME/.local/bin/$f"
done
run rm -rf "$HOME/Library/Caches/localai" "$HOME/Library/Logs/localai"
if [ -d "$STATE/models" ] && ask "Delete the models ($(du -sh "$STATE/models" | cut -f1) in $STATE/models)?"; then run rm -rf "$STATE/models"; fi
if [ -d "$HOME/.config/localai" ] && ask "Delete the settings and the Mac Studio key (~/.config/localai)?"; then run rm -rf "$HOME/.config/localai"; fi
[ "$PURGE" = 1 ] && run rm -rf "$STATE"
echo "Kept: OpenCode's settings (~/.config/opencode) and the packages. To remove those: sudo port uninstall llama.cpp ggml opencode"
