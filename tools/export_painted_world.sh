#!/bin/sh
# Builds the painted-world explorer (style copy) into its own new folder under Documents, then points the
# desktop shortcut at it, so the shortcut always opens the newest build even while an older one is running.
# Keeps the two newest builds.
ROOT="$USERPROFILE/Documents/Warstrategy Painted World"
STAMP=$(date +%Y%m%d-%H%M%S)
D="$ROOT/build-$STAMP"
mkdir -p "$D"
"$LOCALAPPDATA/Programs/Godot/Godot_v4.7.2-stable_win64_console.exe" --path "$(dirname "$0")/.." --headless --export-release "Windows Desktop" "$D/Painted World.exe" || exit 1
[ -f "$D/Painted World.pck" ] || { echo "export failed"; exit 1; }
EXE=$(cygpath -w "$D/Painted World.exe")
powershell -NoProfile -Command "\$s = (New-Object -ComObject WScript.Shell).CreateShortcut([Environment]::GetFolderPath('Desktop') + '\Warstrategy Painted World.lnk'); \$s.TargetPath = '$EXE'; \$s.WorkingDirectory = Split-Path '$EXE'; \$s.Description = 'Walk or fly through a generated painted world'; \$s.Save()"
# remove all but the two newest builds (never a running one: Windows refuses, and that is fine)
ls -1d "$ROOT"/build-* 2>/dev/null | sort | head -n -2 | while read -r OLD; do rm -rf "${OLD:?}" 2>/dev/null; done
echo "built $D"
