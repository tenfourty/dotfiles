#!/bin/sh
# make-pin.sh [INSTALL_SH [OUT]] -- copies the manifest embedded in ../install.sh (between MANIFEST-BEGIN and MANIFEST-END; its own format,
# unchanged) into ./pinned-manifest for the drift check. Run by hand, no sudo, AFTER make-manifest.sh and BEFORE Jeremy's install, then
# again after any change to a hook file. Prints the sha-256 of the pin. Only f and l lines are kept ("a" is install.sh's pin of apply-user.sh).
# Refuses a manifest where: a name is not a plain file name; an f line's sha is not 64 hex digits; a name is listed twice; a symlink's target
# is not the bare name of an f entry (no path, no dangling link, no link to a link, no link out of the folder).
set -eu
PATH=/usr/bin:/bin
D=$(cd "$(dirname "$0")" && pwd -P)
IN=${1:-$D/../install.sh}; OUT=${2:-$D/pinned-manifest}
NEW=$OUT.new
awk '/^# MANIFEST-BEGIN$/{p=1;next} /^# MANIFEST-END$/{p=0} p && /^[fl] /' "$IN" > "$NEW"
bad() { rm -f "$NEW"; echo "make-pin.sh: $*" >&2; exit 1; }
[ -s "$NEW" ] || bad "no manifest lines in $IN"
safe() { case $1 in '' | . | .. | *[!A-Za-z0-9._-]*) return 1 ;; esac; }
while read -r kind a b c; do
    if [ "$kind" = f ]; then
        safe "$c" || bad "unsafe name: $c"
        case $a in *[!0-9a-f]* | '') bad "bad sha-256 for $c" ;; esac
        [ ${#a} -eq 64 ] || bad "bad sha-256 length for $c"
        case $b in x | -) ;; *) bad "bad exec flag for $c" ;; esac
    else
        safe "$b" || bad "unsafe name: $b"
        safe "$a" || bad "unsafe symlink target for $b: $a"
    fi
done < "$NEW"
names=$(awk '$1=="f"{print $4} $1=="l"{print $3}' "$NEW" | sort)
[ "$(printf '%s\n' "$names" | uniq -d | wc -l | tr -d ' ')" = 0 ] || bad "a name is listed twice"
awk '$1=="l"{print $2}' "$NEW" | sort -u | while read -r t; do
    awk -v t="$t" '$1=="f" && $4==t {f=1} END{exit !f}' "$NEW" || { echo "make-pin.sh: symlink target $t is not an f entry" >&2; exit 1; }
done || bad "a symlink target is not the bare name of an f entry"
mv -f "$NEW" "$OUT"
echo "pinned $(grep -c '^f ' "$OUT") files, $(grep -c '^l ' "$OUT") symlinks; sha-256 $(shasum -a 256 < "$OUT" | cut -d' ' -f1)"
