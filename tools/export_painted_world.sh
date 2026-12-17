#!/bin/sh
# Builds the painted-world explorer (style copy) into Documents, where the desktop shortcut points.
D="$USERPROFILE/Documents/Warstrategy Painted World"
mkdir -p "$D"
"$LOCALAPPDATA/Programs/Godot/Godot_v4.7.2-stable_win64_console.exe" --path "$(dirname "$0")/.." --headless --export-release "Windows Desktop" "$D/Painted World.exe"
