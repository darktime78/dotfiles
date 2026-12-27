#!/bin/bash
# AI server on this Mac (github.com/darktime78/mac-studio-ai-server): which models are loaded.
#   AI ai | glimmer | nano | flash | uncensored | creative   engine running in that mode
#   AI off                                                   engine stopped (./install.sh mode off)
#   … + Splash                                               the second engine runs too (./install.sh splash on)
# Hidden on Macs without the server. The mode is written by `./install.sh mode …`.
source "$CONFIG_DIR/colors.sh"
STATE=$HOME/.aiserver

if [[ ! -d $STATE ]]; then
	sketchybar --set "$NAME" drawing=off
	exit 0
fi
mode=$(cat "$STATE/mode" 2>/dev/null)
if launchctl print "gui/$(id -u)/com.local.aiserver.engine" >/dev/null 2>&1; then
	label="AI ${mode:-ai}" color=$TEXT_COLOR
else
	label="AI off" color=$DIM_COLOR
fi
# the second engine, Splash (Inco AI), when it runs
if launchctl print "gui/$(id -u)/com.local.aiserver.splash" >/dev/null 2>&1; then
	label="$label + Splash" color=$TEXT_COLOR
fi
sketchybar --set "$NAME" drawing=on label="$label" label.color="$color"
