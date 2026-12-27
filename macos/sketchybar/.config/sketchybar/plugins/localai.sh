#!/bin/bash
# Local models on this Mac (arch-local-ai): items localai_fim, localai_router, localai_studio.
#   FIM     autocomplete server        Router  agents and chat on this MacBook
#   Mac     the Mac Studio answers the agents (localai studio)
# Bright: running. Click (toggle): start / stop, for Mac: localai studio on / off.
CONFIG_DIR=${CONFIG_DIR:-$HOME/.config/sketchybar}
source "$CONFIG_DIR/colors.sh"
CONF=$HOME/.config/localai/localai.conf
BIN=$HOME/.local/bin/localai
unit=${NAME#localai_}

if [[ ! -r $CONF || ! -x $BIN || ! -e $HOME/.local/bin/localai-darwin.sh ]]; then
	sketchybar --set "$NAME" drawing=off
	exit 0
fi
conf() { sed -n "s/^$1=\"\{0,1\}\([^\" #]*\).*/\1/p" "$CONF" | tail -n1; }
running() {
	case $unit in
	studio)
		local port
		port=$(conf STUDIO_PORT)
		curl -fsS --max-time 2 "http://127.0.0.1:${port:-8090}/localai-studio" 2>/dev/null | grep '"studio_up": true' >/dev/null
		;;
	*) launchctl print "gui/$(id -u)/com.localai.$unit" 2>/dev/null | grep 'state = running' >/dev/null ;;
	esac
}

if [[ $1 == toggle ]]; then
	case $unit in
	studio) if [[ $(conf STUDIO_ENABLED) == 1 ]]; then "$BIN" studio off; else "$BIN" studio on; fi ;;
	*)
		l=gui/$(id -u)/com.localai.$unit
		if running; then launchctl bootout "$l"; else launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/com.localai.$unit.plist"; fi
		;;
	esac >/dev/null 2>&1
	sleep 1
fi
case $unit in fim) label=FIM ;; router) label=Router ;; *) label=Mac ;; esac
if running; then color=$TEXT_COLOR; else color=$DIM_COLOR; fi
sketchybar --set "$NAME" drawing=on label="$label" label.color="$color"
