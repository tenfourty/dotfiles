#!/bin/sh
# make-inputs.sh OUT -- builds the fake-home inputs the old install suites (test-r8 .. test-r18, test-manifest) read, from the r6-shaped
# copies in this folder (the user's ~/.zshenv, ~/.gitconfig and the launchd agent plist as they were BEFORE the 3 Dec 2026 install, taken
# from the .bak-r7 files). Before round 3 the suites built them from the LIVE files, which stopped being r6-shaped when install.sh and round 2
# went live, so every row that applies a config to the fake home failed ("holds neither the old nor the new folder path").
# Reads only this folder, writes only OUT: OUT/zshenv.orig, OUT/gitconfig.orig, OUT/plist.orig (the plist with its home path pointing at
# OUT/fakehome, which the suites rewrite per fake home), OUT/fakehome/.
set -eu
D=$(cd "$(dirname "$0")" && pwd -P)
OUT=${1:?OUT}
mkdir -p "$OUT/fakehome"
cp -p "$D/zshenv.orig" "$OUT/zshenv.orig"
cp -p "$D/gitconfig.orig" "$OUT/gitconfig.orig"
sed "s|/Users/jeremy.brown|$OUT/fakehome|g" "$D/plist.home" > "$OUT/plist.orig"
