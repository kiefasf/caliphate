#!/bin/bash
# Puts the Painted World build just made on GitHub (kiefasf/warstrategy-painted-world) as the release of its
# version, naming its build number in the notes (a hidden line), so installed copies offer the update.
# Run after installer/build_painted_world.sh: bash installer/publish_painted_world.sh 0.1
set -e
V="$1"; [ -n "$V" ] || { echo "give the version, e.g. 0.1"; exit 1; }
R=kiefasf/warstrategy-painted-world
B=$(cat build/pw_build.txt)
if ! gh release view "v$V" -R $R >/dev/null 2>&1; then
  printf 'Warstrategy Painted World %s. Download Painted-World-setup.exe and run it; after that the game updates itself.\n' "$V" > build/pw_notes.txt
  gh release create "v$V" -R $R --target main --title "Painted World $V" --notes-file build/pw_notes.txt
fi
gh release upload "v$V" -R $R build/Painted-World-setup.exe --clobber
gh release view "v$V" -R $R --json body -q .body | sed '/<!-- build [0-9]* -->/d' > build/pw_notes.txt
printf '\n<!-- build %s -->\n' "$B" >> build/pw_notes.txt
gh release edit "v$V" -R $R --notes-file build/pw_notes.txt
rm -f build/pw_notes.txt
echo "v$V now carries build $B"
