#!/bin/sh
# Builds the painted-world explorer (style copy) into its own new folder under Documents, (for testing: the installed copy, which
# updates itself from GitHub, owns the desktop shortcut).
# Keeps the two newest builds.
ROOT="$USERPROFILE/Documents/Warstrategy Painted World"
STAMP=$(date +%Y%m%d-%H%M%S)
D="$ROOT/build-$STAMP"
mkdir -p "$D"
"$LOCALAPPDATA/Programs/Godot/Godot_v4.7.2-stable_win64_console.exe" --path "$(dirname "$0")/.." --headless --export-release "Windows Desktop" "$D/Painted World.exe" || exit 1
[ -f "$D/Painted World.pck" ] || { echo "export failed"; exit 1; }
EXE=$(cygpath -w "$D/Painted World.exe")
# (17 Dec 2026: the desktop shortcut is now the installed copy's, which updates itself; this build is for testing)
# remove all but the two newest builds (never a running one: Windows refuses, and that is fine)
ls -1d "$ROOT"/build-* 2>/dev/null | sort | head -n -2 | while read -r OLD; do rm -rf "${OLD:?}" 2>/dev/null; done
echo "built $D"
