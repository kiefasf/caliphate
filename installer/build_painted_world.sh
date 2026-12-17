#!/bin/bash
# Builds a Painted World release (17 Dec 2026): exports it, packs it, and builds Painted-World-setup.exe with it
# inside, from the game's own setup (installer/setup.cs) under the Painted World's name, so it installs to its own
# folder with its own shortcut and updates itself as the game does. Run from the project: bash installer/build_painted_world.sh 0.1
set -e
V="$1"; [ -n "$V" ] || { echo "give the version, e.g. 0.1"; exit 1; }
G="$LOCALAPPDATA/Programs/Godot/Godot_v4.7.2-stable_win64_console.exe"
N="Warstrategy Painted World"
B=$(date -u +%Y%m%d%H%M)
sed -i "s/^config\/pw_version=.*/config\/pw_version=\"$V\"/; s/^config\/pw_build=.*/config\/pw_build=\"$B\"/" project.godot
mkdir -p build && echo "$B" > build/pw_build.txt
rm -rf build/PaintedWorld && mkdir -p build/PaintedWorld
"$G" --headless --path . --export-release "Windows Desktop" "build/PaintedWorld/$N.exe"
[ -f "build/PaintedWorld/$N.pck" ] || { echo "export failed"; exit 1; }
rm -f build/painted_game.zip
( cd build/PaintedWorld && powershell -NoProfile -Command "Compress-Archive -Path * -DestinationPath ../painted_game.zip -Force" )
sed -e "s/const string Name = \"Warstrategy\";/const string Name = \"$N\";/" \
    -e "s/const string OldName = \"Caliphate\";/const string OldName = \"$N (none)\";/" installer/setup.cs > build/pw_setup.cs
echo "[assembly: System.Reflection.AssemblyVersion(\"$V.0.0\")] [assembly: System.Reflection.AssemblyTitle(\"$N setup\")]" > build/pw_version.cs
W=$(cygpath -w "$PWD")
/c/Windows/Microsoft.NET/Framework64/v4.0.30319/csc.exe -nologo -target:winexe -optimize -out:"$W\\build\\Painted-World-setup.exe" \
  -resource:"$W\\build\\painted_game.zip",game.zip \
  -r:System.IO.Compression.dll -r:System.IO.Compression.FileSystem.dll -r:System.Windows.Forms.dll -r:Microsoft.CSharp.dll -r:System.Core.dll \
  "$W\\build\\pw_setup.cs" "$W\\build\\pw_version.cs"
rm -f build/painted_game.zip build/pw_setup.cs build/pw_version.cs
ls -la build/Painted-World-setup.exe
echo "build $B"
