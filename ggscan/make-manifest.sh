#!/bin/sh
# make-manifest.sh -- rewrites the manifest embedded in install.sh from ./files and ./apply-user.sh. Run by hand, NO sudo, after any
# change to a hook file or to apply-user.sh. install.sh's sha-256 changes with it: pin the new one (it is printed here).
#   sh make-manifest.sh
# Entries: "f SHA256 x|- NAME" (regular file; x = executable), "l TARGET NAME" (symlink), "a SHA256 apply-user.sh".
set -eu
PATH=/usr/bin:/bin
SRC=$(cd "$(dirname "$0")" && pwd -P)
INSTALL=$SRC/install.sh
[ "$(grep -c '^# MANIFEST-BEGIN$' "$INSTALL")" -eq 1 ] && [ "$(grep -c '^# MANIFEST-END$' "$INSTALL")" -eq 1 ] ||
    { echo "make-manifest.sh: $INSTALL needs exactly one MANIFEST-BEGIN and one MANIFEST-END line" >&2; exit 1; }
sha() { shasum -a 256 < "$1" | cut -d' ' -f1; }
safe() { case $1 in '' | *[!A-Za-z0-9._-]*) echo "make-manifest.sh: unsupported name or target: $1" >&2; exit 1 ;; esac; }
BODY=$(mktemp /tmp/make-manifest.XXXXXX) && NEW=$(mktemp /tmp/make-manifest.XXXXXX) || exit 1
trap 'rm -f "$BODY" "$NEW"' EXIT
LC_ALL=C ls -A "$SRC/files" | LC_ALL=C sort | while IFS= read -r n; do
    safe "$n"; p=$SRC/files/$n
    if [ -L "$p" ]; then t=$(readlink "$p"); safe "$t"; echo "l $t $n"
    elif [ -f "$p" ]; then x=-; [ -x "$p" ] && x=x; echo "f $(sha "$p") $x $n"
    else echo "make-manifest.sh: files/$n is neither a regular file nor a symlink" >&2; exit 1; fi
done > "$BODY"
[ -f "$SRC/apply-user.sh" ] && [ ! -L "$SRC/apply-user.sh" ] || { echo "make-manifest.sh: apply-user.sh missing" >&2; exit 1; }
echo "a $(sha "$SRC/apply-user.sh") apply-user.sh" >> "$BODY"
awk -v body="$BODY" '
    /^# MANIFEST-BEGIN$/ { print; while ((getline l < body) > 0) print l; skip = 1; next }
    /^# MANIFEST-END$/ { skip = 0 }
    !skip { print }' "$INSTALL" > "$NEW"
cat "$NEW" > "$INSTALL"   # in place, so the mode and owner stay
sh -n "$INSTALL" || { echo "make-manifest.sh: install.sh no longer parses" >&2; exit 1; }
echo "manifest: $(grep -c '^f ' "$BODY") files, $(grep -c '^l ' "$BODY") symlinks, apply-user.sh"
echo "install.sh sha-256: $(sha "$INSTALL")"
