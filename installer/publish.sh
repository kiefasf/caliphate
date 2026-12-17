#!/bin/bash
# Puts the build just made into the release of its version, replacing the setup there, and names its build number
# in the release's notes (a hidden line), so games of the same version with an older build offer the update
# (your words, 17 Dec 2026: "I want updates to be done from within the app, even though it's the same version").
# Run after installer/build.sh, from the project folder: bash installer/publish.sh 0.6
set -e
V="$1"; [ -n "$V" ] || { echo "give the version, e.g. 0.6"; exit 1; }
B=$(cat build/build.txt)
gh release upload "v$V" build/Warstrategy-setup.exe build/Warstrategy-windows.zip --clobber
# games installed before the rename (17 Dec 2026) look for the setup under the old name: the same setup under
# that name, labelled on the page so it reads as the update for older versions
cp build/Warstrategy-setup.exe build/Caliphate-setup.exe
gh release upload "v$V" "build/Caliphate-setup.exe#Update for versions installed before 17 Dec 2026" --clobber
gh release delete-asset "v$V" Caliphate-windows.zip --yes 2>/dev/null || true
gh release view "v$V" --json body -q .body | sed '/<!-- build [0-9]* -->/d' > build/notes.txt
printf '\n<!-- build %s -->\n' "$B" >> build/notes.txt
gh release edit "v$V" --notes-file build/notes.txt
rm -f build/notes.txt
echo "v$V now carries build $B"
