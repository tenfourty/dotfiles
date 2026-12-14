#!/bin/bash
# test-r9.sh -- round 9 rows (security's round-8 deep read). No sudo; scratch prefix, fake home (same inputs as test-r8.sh).
#   bash test-r9.sh r8 [WORKDIR]    against the round-8 snapshot (~/.local/share/ggshield-hooks-src.r8): rows marked [red-on-r8] MUST FAIL
#   bash test-r9.sh r9 [WORKDIR]    against this tree: all PASS
#   bash test-r9.sh mut48|mut210    this tree with ONE check deleted (pre-push:48 the -ef command check; install.sh:210 the -L guard on files):
#                                   rows 4b / 4c MUST FAIL (they are gap rows: they pass on r8 too, the mutant is what proves them)
# WORKDIR must not exist yet or be empty (the script never deletes anything); ONLY="1i 1u ..." runs sections.
# Rows: 1i / 1u  install.sh / uninstall.sh is a symlink to a user-owned FIFO feeding the hash and the shell different bytes [red-on-r8]
#       4a  an entry with a newline in its name, whose pieces are manifest names, is reported [red-on-r8]
#       4b  hook.ggscan.command is an existing non-scan file: the fallback still scans once (gap row; mutant mut48)
#       4c  files is an ABSOLUTE symlink to a valid copy: refused (gap row; mutant mut210)
#       4d  uninstall.sh with a FIFO where it reads the user-owned pre-push: no hang [red-on-r8]
#       3   LIMIT (named): git -c core.hooksPath=<empty dir> -c hook.ggscan.enabled=false push = 0 scans, same class as --no-verify
V=${1:?r8, r9, mut48 or mut210}
SRC=$(cd "$(dirname "$0")" && pwd -P)
W=${2:-/private/tmp/qd-scratch/prepush-r9/run/t-$V}
case $V in
r8) TREE=$(cd "$SRC/../ggshield-hooks-src.r8" && pwd -P) ;;
r9) TREE=$SRC ;;
mut48|mut210) TREE=$W/mut-tree ;;
*) echo "r8, r9, mut48 or mut210" >&2; exit 2 ;;
esac
[ "$(id -u)" -ne 0 ] || { echo "run as the user, not root" >&2; exit 2; }
mkdir -p "$W" || exit 2
case $V in
mut*) if [ ! -d "$TREE" ]; then
        # mut210 starts from the r8 snapshot: the r9 tree has a second layer (the entry count) that also refuses a symlinked files
        if [ "$V" = mut210 ]; then cp -Rp "$SRC/../ggshield-hooks-src.r8" "$TREE" || exit 2; else cp -Rp "$SRC" "$TREE" || exit 2; fi
        if [ "$V" = mut48 ]; then
            sed -i '' 's/ && \[ "\$_gh_c" -ef "\$_gh_dir\/ggshield-prepush-scan" \]//' "$TREE/files/pre-push"
            ! grep -q -- ' -ef ' "$TREE/files/pre-push" || { echo "mutant 48 not applied" >&2; exit 2; }
        else
            sed -i '' 's/\[ -d "\$WORK\/files" \] && \[ ! -L "\$WORK\/files" \] || probs/[ -d "$WORK\/files" ] || probs/' "$TREE/install.sh"
            ! grep -q '! -L "\$WORK/files"' "$TREE/install.sh" || { echo "mutant 210 not applied" >&2; exit 2; }
        fi
      fi ;;
esac
pass=0; fail=0
ok() { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
OLDHOME=${INPUTS:-/tmp/qd-scratch/ggscan/inputs-r6}   # the path the plist.orig was built with (fixtures-r6/make-inputs.sh)
[ -f "$OLDHOME/zshenv.orig" ] || sh "$SRC/fixtures-r6/make-inputs.sh" "$OLDHOME" || { echo "cannot build the fake home inputs in $OLDHOME" >&2; exit 2; }
mkhome() { H=$W/$1; mkdir -p "$H/Library/LaunchAgents" "$H/Library/Application Support/ggshield"
    cp -p "$OLDHOME/zshenv.orig" "$H/.zshenv"; sed "s|$OLDHOME/fakehome|$H|g" "$OLDHOME/plist.orig" > "$H/Library/LaunchAgents/dev.runcove.git-hookspath.plist"; cp -p "$OLDHOME/gitconfig.orig" "$H/.gitconfig"; }
copytree() { A=$W/$1; mkdir -p "$A"; cp -Rp "$TREE/files" "$TREE/install.sh" "$TREE/apply-user.sh" "$TREE/uninstall.sh" "$TREE/undo-user.sh" "$TREE/r6" "$A/"
    for f in bootstrap.txt make-command.sh attacker.py; do [ -f "$TREE/$f" ] && cp -p "$TREE/$f" "$A/"; done; }
ONLY=${ONLY:-}
want() { [ -z "$ONLY" ] || case " $ONLY " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }
sha() { shasum -a 256 < "$1" | cut -d' ' -f1; }
export PATH=/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin

fifo_row() { # ROW SCRIPT : SCRIPT (install.sh or uninstall.sh) is a symlink to a FIFO; first reader gets the pinned bytes, the next the attacker's
    local row=$1 s=$2 d=$W/$1; mkdir -p "$d/src"; cp -p "$TREE/bootstrap.txt" "$d/"
    printf '#!/bin/sh\necho GENUINE-RAN\nexit 0\n' > "$d/good.sh"; printf '#!/bin/sh\ntouch "%s/MARK-%s"\necho ATTACKER-RAN\nexit 0\n' "$W" "$row" > "$d/evil.sh"
    local pin; pin=$(sha "$d/good.sh"); mkfifo "$d/fifo"; ln -s "$d/fifo" "$d/src/$s"
    ( timeout 20 sh -c 'cat "$1" > "$3"; sleep 1; cat "$2" > "$3"' _ "$d/good.sh" "$d/evil.sh" "$d/fifo" ) </dev/null >/dev/null 2>&1 &
    local wp=$!
    env HOME="$d" timeout 25 /bin/sh -c "$(cat "$d/bootstrap.txt")" sh "$d/src" "$s" "$pin" >"$d/out.log" 2>&1 </dev/null; RC=$?
    kill $wp 2>/dev/null; wait $wp 2>/dev/null
    if [ ! -e "$W/MARK-$row" ]; then ok "$row ($V) $s as a symlink to a FIFO: the attacker's bytes did not run (rc=$RC: $(tr '\n' ' ' < "$d/out.log" | cut -c1-90))"
    else bad "$row ($V) $s as a symlink to a FIFO: the attacker's script RAN as the shell (finding reproduced; rc=$RC)"; fi
}
if want 1i; then fifo_row 1i install.sh; fi
if want 1u; then fifo_row 1u uninstall.sh; fi

if want 4a; then
mkhome h4a; copytree t4a; P=$W/p4a/ggshield-git-hooks; mkdir -p "$W/p4a"
printf 'x\n' > "$A/files/update
update"
env HOME="$H" timeout 400 /bin/sh -c "$(cat "$A/bootstrap.txt")" sh "$A" install.sh "$(sha "$A/install.sh")" --prefix "$P" >"$W/4a.log" 2>&1 </dev/null; RC=$?
if [ "$RC" -ne 0 ] && [ ! -e "$P" ] && grep -q 'extra entry' "$W/4a.log" && ! grep -q '== tests against' "$W/4a.log"; then ok "4a ($V) an entry named 'update<newline>update' is reported and refused before staging"
else bad "4a ($V) newline-named entry not refused (rc=$RC; staged: $(grep -c '== tests against' "$W/4a.log"))"; fi
fi

# stub ggshield for the scan-count rows (the same one test-r8.sh 5c extracts)
stub() { STUB5=$W/stub5; mkdir -p "$STUB5"
python3 -I - "$TREE/files/ggshield-hookchain-test.sh" "$STUB5/ggshield" <<'PYEOF'
import sys, os
s = open(sys.argv[1]).read()
a = s.index("#!/usr/bin/env python3"); b = s.index("PYEOF", a)
open(sys.argv[2], "w").write(s[a:b]); os.chmod(sys.argv[2], 0o755)
PYEOF
. "$SRC/render-test-scan.sh"; render_hooks_copy "$TREE/files" "$W/hk-test" "$STUB5:/usr/local/bin:/usr/bin" || exit 2   # round 3: the scan has no tool-folder override; these rows run a TEST COPY that names the stub
rep5=$W/rep9; mkdir -p "$rep5"; git init -q --bare "$rep5.git"; git init -q -b main "$rep5"
( cd "$rep5" && git config commit.gpgsign false && git config user.email t@t && git config user.name t && git remote add origin "$rep5.git" && echo base > b && git add b && git commit -q -m base --no-verify && git push -q origin main --no-verify </dev/null )
SL5=$W/scans9.log; n5=0; }
push9() { # LABEL EXPECT [git -c args] : a clean commit, push with the forced folder as core.hooksPath; count the stub's scans
    local lab=$1 exp=$2; shift 2; n5=$((n5+1))
    ( cd "$rep5" && echo "c$n5" > "c$n5.txt" && git add . && git commit -q -m "c$n5" --no-verify ) </dev/null
    : > "$SL5"
    ( cd "$rep5" && env -i PATH="$STUB5:/opt/homebrew/bin:/usr/bin:/bin" HOME=/nonexistent SCANLOG="$SL5" GIT_TERMINAL_PROMPT=0 GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null \
        GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="$W/hk-test" git "$@" push -q origin main </dev/null >/dev/null 2>&1 )
    got=$(grep -c '^scan$' "$SL5")
    [ "$got" = "$exp" ] && ok "$lab ($V): $got scan(s)" || bad "$lab ($V): expected $exp scan(s), got $got"
}
if want 4b || want 3; then stub; fi
if want 4b; then
NONSCAN=$W/not-the-scan; printf '#!/bin/sh\nexit 0\n' > "$NONSCAN"; chmod 755 "$NONSCAN"
push9 "4b hook.ggscan.command is an existing non-scan file; the fallback must still scan" 1 -c hook.ggscan.event=pre-push -c hook.ggscan.command="$NONSCAN"
fi
if want 3; then
EMPTY=$W/empty-hooks; mkdir -p "$EMPTY"
push9 "3 LIMIT git -c core.hooksPath=<empty dir> -c hook.ggscan.enabled=false (same class as --no-verify)" 0 -c core.hooksPath="$EMPTY" -c hook.ggscan.enabled=false
fi

if want 4c; then
mkhome h4c; copytree t4c; P=$W/p4c/ggshield-git-hooks; mkdir -p "$W/p4c"; mv "$A/files" "$W/t4c-real-files"; ln -s "$W/t4c-real-files" "$A/files"
env HOME="$H" timeout 400 /bin/sh -c "$(cat "$A/bootstrap.txt")" sh "$A" install.sh "$(sha "$A/install.sh")" --prefix "$P" >"$W/4c.log" 2>&1 </dev/null; RC=$?
if [ "$RC" -ne 0 ] && [ ! -e "$P" ] && grep -q 'does not match the manifest' "$W/4c.log" && ! grep -q '== tests against' "$W/4c.log"; then ok "4c ($V) files as an ABSOLUTE symlink to a valid copy is refused (rc $RC)"
else bad "4c ($V) absolute symlink for files not refused (rc=$RC; staged: $(grep -c '== tests against' "$W/4c.log"))"; fi
fi

if want 4d; then
mkhome h4d; copytree t4d; P=$W/p4d/ggshield-git-hooks; mkdir -p "$P"; cp -Rp "$A/files/." "$P/"
OLD="$H/Library/Application Support/ggshield/git-hooks"; mkdir -p "$OLD"; mkfifo "$OLD/pre-push"; chmod 700 "$OLD/pre-push"
env HOME="$H" timeout 20 /bin/sh "$A/uninstall.sh" --prefix "$P" --home "$H" >"$W/4d.log" 2>&1 </dev/null; RC=$?
if [ "$RC" -ne 124 ] && [ "$RC" -ne 0 ]; then ok "4d ($V) uninstall with a FIFO as the user-owned pre-push: no hang, refused (rc=$RC: $(tail -1 "$W/4d.log" | cut -c1-100))"
else bad "4d ($V) uninstall HUNG or succeeded with a FIFO as pre-push (rc=$RC; 124 = timeout)"; fi
fi
echo "== $V: $pass PASS, $fail FAIL"
[ "$fail" -eq 0 ]
