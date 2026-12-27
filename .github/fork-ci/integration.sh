#!/bin/bash
# End-to-end checks against a debug build: integration.sh path/to/DockDoor.app
#
# Starts the build with a clean log, opens TextEdit windows, presses the
# Window Switcher shortcut (Option+Tab, the default) through synthetic key
# events and attaches a virtual display. The terminal running it needs
# Accessibility access. It quits any running DockDoor and writes to the debug
# build's own preferences (com.ethanbills.DockDoor.debug), not a release's.
set -uo pipefail

APP=${1:?path to a debug DockDoor.app}
APP=$(cd "$(dirname "$APP")" && pwd)/$(basename "$APP")
cd "$(dirname "$0")" || exit 2
TOOLS=$(mktemp -d)
DOMAIN=com.ethanbills.DockDoor.debug
LOG=$HOME/Library/Logs/DockDoor/DockDoor-Debug.log

clang -fobjc-arc -framework Cocoa -framework CoreGraphics vdisplay.m -o "$TOOLS/vdisplay" || exit 2
swiftc -O itest.swift -o "$TOOLS/itest" || exit 2

defaults write $DOMAIN launched -bool true
defaults write $DOMAIN debugMode -bool true
defaults write $DOMAIN enableWindowSwitcher -bool true
# No update prompt in front of the test windows
defaults write $DOMAIN SUEnableAutomaticChecks -bool false
defaults write $DOMAIN SUHasLaunchedBefore -bool true
pkill -x DockDoor
sleep 1
rm -f "$LOG" "$LOG.1"

"$APP/Contents/MacOS/DockDoor" >"$TOOLS/dockdoor.out" 2>&1 &
APP_PID=$!
trap 'kill $APP_PID 2>/dev/null; pkill -x TextEdit' EXIT
# Past the launch-time recovery pass, which resets the event taps (and with
# them any switcher session) up to 17 s after the first screen change.
sleep 30
if ! kill -0 $APP_PID 2>/dev/null; then
    echo "DockDoor exited at launch:"
    tail -40 "$TOOLS/dockdoor.out"
    exit 2
fi

status=0
"$TOOLS/itest" switcher || status=1
"$TOOLS/itest" presence "$TOOLS/vdisplay" || status=1

echo "== DockDoor debug log (last 150 lines)"
tail -150 "$LOG" 2>/dev/null
exit $status
