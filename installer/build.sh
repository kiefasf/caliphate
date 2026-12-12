#!/bin/bash
# Builds a release: exports the game, packs it, and builds Caliphate-setup.exe with the game inside.
# Run from the project folder: bash installer/build.sh 0.4
set -e
V="$1"; [ -n "$V" ] || { echo "give the version, e.g. 0.4"; exit 1; }
G="$LOCALAPPDATA/Programs/Godot/Godot_v4.7.2-stable_win64_console.exe"
# the version the game knows itself by (its update check compares it with the newest release)
sed -i "s/^config\/version=.*/config\/version=\"$V\"/" project.godot
grep -q '^config/version=' project.godot || sed -i "s/^config\/name=\"Caliphate\"/config\/name=\"Caliphate\"\nconfig\/version=\"$V\"/" project.godot
mkdir -p build/Caliphate
"$G" --headless --path . --export-release "Windows Desktop" build/Caliphate/Caliphate.exe
rm -f build/Caliphate-windows.zip build/game.zip
( cd build/Caliphate && powershell -NoProfile -Command "Compress-Archive -Path * -DestinationPath ../Caliphate-windows.zip -Force" )
cp build/Caliphate-windows.zip build/game.zip
echo "[assembly: System.Reflection.AssemblyVersion(\"$V.0.0\")] [assembly: System.Reflection.AssemblyTitle(\"Caliphate setup\")]" > build/version.cs
W=$(cygpath -w "$PWD")
/c/Windows/Microsoft.NET/Framework64/v4.0.30319/csc.exe -nologo -target:winexe -optimize -out:"$W\\build\\Caliphate-setup.exe" \
  -resource:"$W\\build\\game.zip",game.zip \
  -r:System.IO.Compression.dll -r:System.IO.Compression.FileSystem.dll -r:System.Windows.Forms.dll -r:Microsoft.CSharp.dll -r:System.Core.dll \
  "$W\\installer\\setup.cs" "$W\\build\\version.cs"
rm -f build/game.zip build/version.cs
ls -la build/Caliphate-setup.exe build/Caliphate-windows.zip
