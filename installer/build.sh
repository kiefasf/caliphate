#!/bin/bash
# Builds a release: exports the game, packs it, and builds Warstrategy-setup.exe with the game inside.
# Run from the project folder: bash installer/build.sh 0.4
set -e
V="$1"; [ -n "$V" ] || { echo "give the version, e.g. 0.4"; exit 1; }
G="$LOCALAPPDATA/Programs/Godot/Godot_v4.7.2-stable_win64_console.exe"
# the version the game knows itself by (its update check compares it with the newest release)
sed -i "s/^config\/version=.*/config\/version=\"$V\"/" project.godot
# the build number (your words, 17 Dec 2026: "I want updates to be done from within the app, even though it's the
# same version"): the time of the build, UTC. installer/publish.sh names it in the release's notes.
B=$(date -u +%Y%m%d%H%M)
grep -q '^config/build=' project.godot && sed -i "s/^config\/build=.*/config\/build=\"$B\"/" project.godot || sed -i "s/^config\/version=.*/&\nconfig\/build=\"$B\"/" project.godot
mkdir -p build && echo "$B" > build/build.txt
grep -q '^config/version=' project.godot || sed -i "s/^config\/name=\"Warstrategy\"/config\/name=\"Warstrategy\"\nconfig\/version=\"$V\"/" project.godot
mkdir -p build/Warstrategy
"$G" --headless --path . --export-release "Windows Desktop" build/Warstrategy/Warstrategy.exe
cp "installer/HOW TO PLAY.txt" build/Warstrategy/   # (the players' short guide, beside the game)
rm -f build/Warstrategy-windows.zip build/game.zip
( cd build/Warstrategy && powershell -NoProfile -Command "Compress-Archive -Path * -DestinationPath ../Warstrategy-windows.zip -Force" )
cp build/Warstrategy-windows.zip build/game.zip
echo "[assembly: System.Reflection.AssemblyVersion(\"$V.0.0\")] [assembly: System.Reflection.AssemblyTitle(\"Warstrategy setup\")]" > build/version.cs
W=$(cygpath -w "$PWD")
/c/Windows/Microsoft.NET/Framework64/v4.0.30319/csc.exe -nologo -target:winexe -optimize -out:"$W\\build\\Warstrategy-setup.exe" \
  -resource:"$W\\build\\game.zip",game.zip \
  -r:System.IO.Compression.dll -r:System.IO.Compression.FileSystem.dll -r:System.Windows.Forms.dll -r:Microsoft.CSharp.dll -r:System.Core.dll \
  "$W\\installer\\setup.cs" "$W\\build\\version.cs"
rm -f build/game.zip build/version.cs
ls -la build/Warstrategy-setup.exe build/Warstrategy-windows.zip
echo "build $B"
