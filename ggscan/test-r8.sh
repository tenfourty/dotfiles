#!/bin/bash
# test-r8.sh -- round 8 tests for security's round-7 findings 2, 3 and 5. No sudo, nothing live is touched: scratch prefix, fake home.
#   bash test-r8.sh r7 [WORKDIR]     run the rows against the round-7 tree (~/.local/share/ggshield-hooks-src.r7): rows 2a and 3a MUST FAIL
#   bash test-r8.sh r8 [WORKDIR]     run the rows against this tree: all must PASS
# Rows (the same assertion for both trees, so a FAIL on r7 is the reproduction of the finding):
#   2a  a process running as the user rewrites the tail of the file `sh` is executing, after the checks and during the long step:
#       the rewritten line must NOT run                                                       (finding 2)
#   3a  the command line must not run a program found through the caller's PATH: fake shasum, sudo, sh first on PATH   (finding 3)
# Rows for round 8 only (r8): 2b pin mismatch refused; 2c tree changed during the run is not what is installed; 2d `files` swapped for a
#   symlink refused; 3b hostile PATH, ENV, BASH_ENV, CDPATH, HOME: no fake runs; 3c the home comes from dscl, not $HOME;
#   5c (both trees) finding 5: config hook unavailable, forced folder only: 1 scan; r7 gives 0 (MUST FAIL on r7)
#   5a the /etc/gitconfig step (scratch file): added, kept beside existing content, idempotent, read back by git, undone;
#   5b scans per push with the hook in the system file only (HOME gone, GIT_CONFIG_GLOBAL=/dev/null, env -i with PATH only),
#      with it in both files (git runs it once), and the NOSYSTEM / SYSTEM=/dev/null limits.
V=${1:?r7 or r8}
SRC=$(cd "$(dirname "$0")" && pwd -P)
case $V in r7) TREE=$(cd "$SRC/../ggshield-hooks-src.r7" && pwd -P) ;; r8) TREE=$SRC ;; *) echo "r7 or r8" >&2; exit 2 ;; esac
W=${2:-/tmp/qd-scratch/prepush-r8/t-$V}
[ "$(id -u)" -ne 0 ] || { echo "run as the user, not root" >&2; exit 2; }
[ -z "${ONLY:-}" ] && rm -rf "$W"; mkdir -p "$W" || exit 2
# round 34 (18 Dec 2026): a full run takes ~45 min of awake time, and an idle Mac sleeps (pmset: "Idle Sleep" at the start of row 5a, then a
# 15-minute dark-wake cycle in which the suite got a few seconds of CPU). The 15 Dec run "hung" after row 5a for that reason: nothing was
# stuck, the machine was asleep and the 900 s cap was measured against a clock that stopped. Hold an idle-sleep assertion for the life of this
# script (-i alone is not enough: measured, a dark wake ends in "Maintenance Sleep" despite it; -s holds on AC power; caffeinate exits by itself when this shell does); no setting of the machine is changed.
[ -x /usr/bin/caffeinate ] && { /usr/bin/caffeinate -i -s -w $$ </dev/null >/dev/null 2>&1 & }
pass=0; fail=0
ok() { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
OLDHOME=${INPUTS:-/tmp/qd-scratch/ggscan/inputs-r6}
# the fake home is built from the r6-shaped fixtures kept beside this script (round 3: no longer from the live files, which are not r6-shaped any more)
[ -f "$OLDHOME/zshenv.orig" ] || sh "$SRC/fixtures-r6/make-inputs.sh" "$OLDHOME" || { echo "cannot build the fake home inputs" >&2; exit 2; }
mkhome() { # NAME -> $H : a fake home like the live one
    H=$W/$1; mkdir -p "$H/Library/LaunchAgents" "$H/Library/Application Support/ggshield"
    cp -p "$OLDHOME/zshenv.orig" "$H/.zshenv"; sed "s|$OLDHOME/fakehome|$H|g" "$OLDHOME/plist.orig" > "$H/Library/LaunchAgents/dev.runcove.git-hookspath.plist"; cp -p "$OLDHOME/gitconfig.orig" "$H/.gitconfig"
}
copytree() { # NAME -> $A : a fresh user-writable copy of the tree (what Jeremy's source folder is)
    A=$W/$1; mkdir -p "$A"; cp -Rp "$TREE/files" "$TREE/install.sh" "$TREE/apply-user.sh" "$TREE/uninstall.sh" "$TREE/undo-user.sh" "$TREE/r6" "$A/"
    for f in bootstrap.txt make-command.sh attacker.py; do [ -f "$TREE/$f" ] && cp -p "$TREE/$f" "$A/"; done
}
# round 28: every scratch install runs under `timeout -k 10 $ITO` (seconds; a full install takes about 135 s), so a stuck one is killed and its row FAILS (rc 124, or 137 when -k's SIGKILL ends it) instead of hanging the suite
ITO=${ITO:-400}
tmo() { case $1 in 124 | 137) echo "     install TIMED OUT after ${ITO}s and was killed (rc $1; 124 = timeout's own, 137 = SIGKILL after -k): its row fails" ;; esac; return 0; }
ONLY=${ONLY:-}   # e.g. ONLY="2c 2d" runs just those sections (each install takes about a minute)
want() { if [ -z "$ONLY" ] || case " $ONLY " in *" $1 "*) true ;; *) false ;; esac; then echo "== row $1 start ($(date +%H:%M:%S))"; return 0; fi; return 1; }
sha() { shasum -a 256 < "$1" | cut -d' ' -f1; }
# how the tree is started (test mode, as the user): r7 = `sh install.sh`; r8 = the inline command's text (bootstrap.txt), without the sudo
start() { # NAME EXTRA-ARGS... : sets OUT, RC ; uses $A $H $P
    local log=$W/$1.log; shift
    if [ "$V" = r8 ]; then
        env HOME="$H" timeout -k 10 "$ITO" /bin/sh -c "$(cat "$A/bootstrap.txt")" sh "$A" install.sh "$(sha "$A/install.sh")" --prefix "$P" "$@" >"$log" 2>&1 </dev/null; RC=$?; tmo "$RC"
    else
        env HOME="$H" timeout -k 10 "$ITO" /bin/sh "$A/install.sh" --prefix "$P" "$@" >"$log" 2>&1 </dev/null; RC=$?; tmo "$RC"
    fi
    OUT=$(cat "$log")
}

# ---- 2a. the tail-rewrite race
if want 2a; then
mkhome h2a; copytree t2a; P=$W/p2a/ggshield-git-hooks; mkdir -p "$W/p2a"; MARK=$W/MARK-2a; LOG=$W/race.log; : > "$LOG"
python3 -I "$SRC/attacker.py" "$LOG" '== tests against the staged folder' "$A/install.sh" "$MARK" 600 > "$W/attacker.out" 2>&1 &
APID=$!
# the victim writes its log where the attacker watches
if [ "$V" = r8 ]; then
    env HOME="$H" timeout -k 10 "$ITO" /bin/sh -c "$(cat "$A/bootstrap.txt")" sh "$A" install.sh "$(sha "$A/install.sh")" --prefix "$P" >"$LOG" 2>&1 </dev/null; RC=$?; tmo "$RC"
else
    env HOME="$H" timeout -k 10 "$ITO" /bin/sh "$A/install.sh" --prefix "$P" >"$LOG" 2>&1 </dev/null; RC=$?; tmo "$RC"
fi
sleep 1; kill $APID 2>/dev/null; wait $APID 2>/dev/null
echo "     2a attacker: $(cat "$W/attacker.out"); victim rc=$RC; victim finished: $(grep -c 'install.sh: done' "$LOG")"
# round 17: the row cannot pass vacuously. The attacker writes $MARK.attacker-ran after it rewrote the script, and the rewritten line is
# looked for in the file the victim ran; without both, the row FAILS (the attacker never ran, so "the tail did not run" would prove nothing).
if [ ! -e "$MARK.attacker-ran" ] || ! grep -q "^touch $MARK\$" "$A/install.sh"; then bad "2a ($V) the attacker did not run (no $MARK.attacker-ran, or its line is not in the script): the row proves nothing"
elif [ ! -e "$MARK" ]; then ok "2a ($V) the attacker rewrote the tail (marker written by the attacker) and the rewritten tail did not run"; else bad "2a ($V) the attacker's rewritten tail RAN as the victim shell (finding 2 reproduced)"; fi
[ "$V" = r8 ] && { [ "$RC" -eq 0 ] && grep -q 'install.sh: done' "$LOG" && ok "2a ($V) the install itself finished normally" || bad "2a ($V) the install did not finish (rc=$RC)"; }

fi
# ---- 3a. the command line and the programs it finds
if want 3a; then
FAKE=$W/fakebin; mkdir -p "$FAKE" "$W/marks"
for c in shasum sudo sh bash mktemp cp cut rm env sed awk cat stat chmod chown install id dscl ls find readlink basename dirname mv git python3 grep tr head tail wc sort date; do
    printf '#!/bin/sh\ntouch "%s/marks/%s"\nexit 0\n' "$W" "$c" > "$FAKE/$c"; chmod 755 "$FAKE/$c"
done
if [ "$V" = r7 ]; then
    # the round-7 page's command line, verbatim in shape: bare shasum, sudo and sh, found through the caller's PATH
    mkdir -p "$W/line7"; cp -p "$TREE/install.sh" "$W/line7/"
    LINE="cd $W/line7 && echo \"$(sha "$TREE/install.sh")  install.sh\" | shasum -a 256 -c - && sudo sh install.sh"
    echo "     r7 command line: $LINE"
    env PATH="$FAKE:/usr/bin:/bin" /bin/sh -c "$LINE" >/dev/null 2>&1 </dev/null
    ran=$(ls "$W/marks" | tr '\n' ' ')
    if [ -z "$ran" ]; then ok "3a ($V) no program of the command line came from the caller's PATH"; else bad "3a ($V) the command line ran FAKE programs from the caller's PATH: $ran(finding 3 reproduced)"; fi
else
    # the round-8 line: /usr/bin/sudo /bin/sh -c '<bootstrap.txt>' ...; statically absolute, and dynamically no fake runs
    LINE=$(sh "$TREE/make-command.sh" "$TREE" | sed -n '2p')
    case $LINE in "/usr/bin/sudo /bin/sh -c 'PATH=/usr/bin:/bin:/usr/sbin:/sbin; unset ENV BASH_ENV CDPATH; "*) ok "3a (r8) the command line starts /usr/bin/sudo /bin/sh -c and the inline text sets its own PATH first" ;; *) bad "3a (r8) the command line does not start as expected: ${LINE:0:150}" ;; esac
    mkhome h3a; copytree t3a; P=$W/p3a/ggshield-git-hooks; mkdir -p "$W/p3a"
    env PATH="$FAKE:/usr/bin:/bin" BASH_ENV="$FAKE/cat" ENV="$FAKE/cat" CDPATH="$FAKE:$W" HOME="$H" timeout -k 10 "$ITO" /bin/sh -c "$(cat "$A/bootstrap.txt")" sh "$A" install.sh "$(sha "$A/install.sh")" --prefix "$P" >"$W/3a.log" 2>&1 </dev/null; RC=$?; tmo "$RC"
    ran=$(ls "$W/marks" | tr '\n' ' ')
    if [ -z "$ran" ] && [ "$RC" -eq 0 ] && grep -q 'install.sh: done' "$W/3a.log"; then ok "3a (r8) hostile PATH (fake shasum, sh, mktemp, cp ...), ENV, BASH_ENV, CDPATH: no fake ran, install finished"; else bad "3a (r8) fakes ran [$ran] or the install failed (rc=$RC)"; tail -5 "$W/3a.log"; fi
fi

fi
# ---- 5c. finding 5, both trees: a push whose git did not run the config hook still gets exactly one scan from the folder's pre-push.
# r7 (chain only) gets 0 scans: that is the reproduction. Uses the tree's own files folder as core.hooksPath and a stub ggshield; no install.
if want 5c; then
STUB5=$W/stub5; mkdir -p "$STUB5"
python3 -I - "$TREE/files/ggshield-hookchain-test.sh" "$STUB5/ggshield" <<'PYEOF'
import sys, os
s = open(sys.argv[1]).read()
a = s.index("#!/usr/bin/env python3"); b = s.index("PYEOF", a)
open(sys.argv[2], "w").write(s[a:b]); os.chmod(sys.argv[2], 0o755)
PYEOF
. "$SRC/render-test-scan.sh"; render_hooks_copy "$TREE/files" "$W/hk-test" "$STUB5:/usr/local/bin:/usr/bin" || exit 2   # round 3: the scan has no tool-folder override; these rows run a TEST COPY that names the stub
rep5=$W/rep5c; mkdir -p "$rep5"; git init -q --bare "$rep5.git"; git init -q -b main "$rep5"
( cd "$rep5" && git config commit.gpgsign false && git config user.email t@t && git config user.name t && git remote add origin "$rep5.git" && echo base > b && git add b && git commit -q -m base --no-verify && git push -q origin main --no-verify </dev/null )
SL5=$W/scans5c.log; n5=0
push5c() { # LABEL [git -c args] : a clean commit, push with the config hook unavailable; count the stub's scans
    local lab=$1; shift; n5=$((n5+1))
    ( cd "$rep5" && echo "c$n5" > "c$n5.txt" && git add . && git commit -q -m "c$n5" --no-verify ) </dev/null
    : > "$SL5"
    ( cd "$rep5" && env -i PATH="$STUB5:/usr/bin:/bin" HOME=/nonexistent SCANLOG="$SL5" GIT_TERMINAL_PROMPT=0 GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null \
        GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="$W/hk-test" git "$@" push -q origin main </dev/null >/dev/null 2>&1 )
    got=$(grep -c '^scan$' "$SL5")
    [ "$got" = 1 ] && ok "5c ($V) $lab: 1 scan" || bad "5c ($V) $lab: expected 1 scan, got $got (finding 5 reproduced)"
}
push5c "no global config (GIT_CONFIG_GLOBAL=/dev/null, no system file), forced folder only"
push5c "git -c hook.ggscan.enabled=false" -c hook.ggscan.enabled=false
fi
if [ "$V" = r8 ]; then
if want 2b; then
# ---- 2b. pin mismatch
mkhome h2b; copytree t2b; P=$W/p2b/ggshield-git-hooks; mkdir -p "$W/p2b"; PIN=$(sha "$A/install.sh"); echo 'touch '"$W"'/MARK-2b' >> "$A/install.sh"
env HOME="$H" timeout 300 /bin/sh -c "$(cat "$A/bootstrap.txt")" sh "$A" install.sh "$PIN" --prefix "$P" >"$W/2b.log" 2>&1 </dev/null; RC=$?
if [ "$RC" -ne 0 ] && grep -q 'does not match the pin' "$W/2b.log" && [ ! -e "$W/MARK-2b" ] && [ ! -e "$P" ]; then ok "2b a changed install.sh is refused by the pin on the copy (rc $RC), nothing run, nothing installed"; else bad "2b pin mismatch (rc=$RC)"; cat "$W/2b.log" | tail -3; fi
fi
if want 2c; then
# ---- 2c. the source tree changed WHILE the install runs: what is installed is the checked copy
mkhome h2c; copytree t2c; P=$W/p2c/ggshield-git-hooks; mkdir -p "$W/p2c"; LOG2=$W/race2.log; : > "$LOG2"; GOOD=$(sha "$A/files/pre-push")
( for i in $(seq 1 6000); do grep -q '== tests against the staged folder' "$LOG2" && { echo '# evil' >> "$A/files/pre-push"; echo 'touch '"$W"'/MARK-2c' >> "$A/files/ggshield-prepush-scan"; exit 0; }; sleep 0.05; done ) &
CPID=$!
env HOME="$H" timeout -k 10 "$ITO" /bin/sh -c "$(cat "$A/bootstrap.txt")" sh "$A" install.sh "$(sha "$A/install.sh")" --prefix "$P" >"$LOG2" 2>&1 </dev/null; RC=$?; tmo "$RC"; wait $CPID
if [ "$RC" -eq 0 ] && [ "$(sha "$P/pre-push")" = "$GOOD" ] && [ "$(sha "$A/files/pre-push")" != "$GOOD" ]; then ok "2c the source tree changed during the run; the installed pre-push is still the checked bytes"; else bad "2c installed pre-push differs or the run failed (rc=$RC)"; fi
fi
if want 2d; then
# ---- 2d. files/ swapped for a symlink to another folder, before the run
mkhome h2d; copytree t2d; P=$W/p2d/ggshield-git-hooks; mkdir -p "$W/p2d"; mv "$A/files" "$A/files.real"; ln -s files.real "$A/files"
env HOME="$H" timeout 300 /bin/sh -c "$(cat "$A/bootstrap.txt")" sh "$A" install.sh "$(sha "$A/install.sh")" --prefix "$P" >"$W/2d.log" 2>&1 </dev/null; RC=$?
if [ "$RC" -ne 0 ] && [ ! -e "$P" ] && grep -q 'does not match the manifest' "$W/2d.log"; then ok "2d files/ replaced by a symlink is refused (rc $RC), nothing installed"; else bad "2d files symlink (rc=$RC)"; tail -3 "$W/2d.log"; fi
fi
if want 3c; then
# ---- 3c. the home is read with dscl from the user name, not from HOME
U=$(id -un); real=$(dscl . -read "/Users/$U" NFSHomeDirectory 2>/dev/null | sed -n 's/^NFSHomeDirectory: //p')
if grep -q "dscl . -read \"/Users/\$SUDO_USER\" NFSHomeDirectory" "$TREE/install.sh" && [ "$(HOME=/nonexistent; dscl . -read "/Users/$U" NFSHomeDirectory 2>/dev/null | sed -n 's/^NFSHomeDirectory: //p')" = "$real" ] && [ -d "$real" ]; then ok "3c install.sh takes the home from dscl for SUDO_USER (same answer with HOME=/nonexistent: $real)"; else bad "3c dscl home"; fi

fi
if want 5a; then
# ---- 5a. the /etc/gitconfig step against a scratch file
mkhome h5; copytree t5; P=$W/p5/ggshield-git-hooks; mkdir -p "$W/p5"; EG=$W/etc-gitconfig; printf '[core]\n\tfoo = bar\n' > "$EG"
start 5a-install --etc-gitconfig "$EG"
if [ "$RC" -eq 0 ] && [ "$(git config --file "$EG" --get hook.ggscan.command)" = "$P/ggshield-prepush-scan" ] && [ "$(git config --file "$EG" --get core.foo)" = bar ] && [ "$(grep -c '^# BEGIN ggshield-prepush' "$EG")" -eq 1 ] && [ -f "$EG.pre-r8" ]; then ok "5a install adds the hook.ggscan block to the system file, keeps the content, keeps a .pre-r8 copy"; else bad "5a install (rc=$RC)"; tail -5 "$W/5a-install.log"; fi
rm -rf "$W/p5/ggshield-git-hooks"; mkdir -p "$W/p5"
start 5a-again --etc-gitconfig "$EG"
[ "$RC" -eq 0 ] && [ "$(grep -c '^# BEGIN ggshield-prepush' "$EG")" -eq 1 ] && ok "5a a second install leaves exactly one block" || bad "5a second install (rc=$RC)"
mkdir -p "$H/Library/Application Support/ggshield/git-hooks"; cp -p "$TREE/r6/pre-push" "$H/Library/Application Support/ggshield/git-hooks/pre-push"
env HOME="$H" timeout 300 /bin/sh "$A/uninstall.sh" --prefix "$P" --home "$H" --etc-gitconfig "$EG" >"$W/5a-un.log" 2>&1 </dev/null; RC=$?
if [ "$RC" -eq 0 ] && ! grep -q ggshield-prepush "$EG" && [ "$(git config --file "$EG" --get core.foo)" = bar ] && [ ! -e "$EG.pre-r8" ] && [ ! -e "$P" ]; then ok "5a uninstall takes the block out, keeps the rest, removes the .pre-r8 copy and the folder"; else bad "5a uninstall (rc=$RC)"; tail -5 "$W/5a-un.log"; fi
fi
if want 5a2; then
# a file install.sh created itself goes away again
copytree t5c; mkhome h5b; P=$W/p5b/ggshield-git-hooks; mkdir -p "$W/p5b"; EG2=$W/etc-gitconfig2; rm -f "$EG2"
start 5a-new --etc-gitconfig "$EG2"; [ "$RC" -eq 0 ] && [ -f "$EG2" ] && [ ! -e "$EG2.pre-r8" ] && ok "5a install creates the system file when there is none" || bad "5a create (rc=$RC)"
mkdir -p "$H/Library/Application Support/ggshield/git-hooks"; cp -p "$TREE/r6/pre-push" "$H/Library/Application Support/ggshield/git-hooks/pre-push"
env HOME="$H" timeout 300 /bin/sh "$A/uninstall.sh" --prefix "$P" --home "$H" --etc-gitconfig "$EG2" >"$W/5a-un2.log" 2>&1 </dev/null; RC=$?
[ "$RC" -eq 0 ] && [ ! -e "$EG2" ] && ok "5a uninstall removes a system file it created" || { bad "5a remove created file (rc=$RC)"; tail -3 "$W/5a-un2.log"; }
fi
if want 5a3; then
# a system file that is a symlink is left alone
copytree t5d; mkhome h5c; P=$W/p5c/ggshield-git-hooks; mkdir -p "$W/p5c"; ln -sf "$W/etc-gitconfig" "$W/etc-link"
start 5a-link --etc-gitconfig "$W/etc-link"; [ "$RC" -ne 0 ] && printf '%s' "$OUT" | grep -q 'not a plain file' && ok "5a a symlinked system file is refused" || bad "5a symlink (rc=$RC)"

fi
if want 5b; then
# ---- 5b. scans per push (stub ggshield, the scratch install's scan script)
STUB=$W/stubbin; mkdir -p "$STUB"
python3 -I - "$TREE/files/ggshield-hookchain-test.sh" "$STUB/ggshield" <<'PYEOF'
import sys
s = open(sys.argv[1]).read()
a = s.index("#!/usr/bin/env python3"); b = s.index("PYEOF", a)
open(sys.argv[2], "w").write(s[a:b]); import os; os.chmod(sys.argv[2], 0o755)
PYEOF
SYS=$W/sysconf; HOOKP=$P
mkhome h5d; P5=$W/p5d/ggshield-git-hooks; mkdir -p "$W/p5d"; P=$P5; copytree t5b; EG3=$W/etc-gitconfig3; : > "$EG3"
start 5b-install --etc-gitconfig "$EG3"; [ "$RC" -eq 0 ] || { bad "5b install for the scan rows (rc=$RC)"; }
. "$SRC/render-test-scan.sh"; render_scan_file "$P5/ggshield-prepush-scan" "$STUB:/usr/local/bin:/usr/bin" || bad "5b the scratch install's scan could not be rendered with the stub folder"   # round 3: the scan has no tool-folder override; the SCRATCH install (never the real one) gets the stub folder in its one tool-folder line
SCANLOG=$W/scans5.log; export SCANLOG
rep=$W/rep; mkdir -p "$rep"; git init -q --bare "$rep.git"; git init -q -b main "$rep"
( cd "$rep" && git config commit.gpgsign false && git config user.email t@t && git config user.name t && git remote add origin "$rep.git" && echo base > b && git add b && git commit -q -m base --no-verify && git push -q origin main --no-verify </dev/null )
n=0
scans() { # LABEL EXPECT ENV...  : a clean unpushed commit, then push under the env; count scans of the stub
    local lab=$1 exp=$2; shift 2; n=$((n+1))
    ( cd "$rep" && echo "c$n" > "c$n.txt" && git add . && git commit -q -m "c$n" --no-verify ) </dev/null
    : > "$SCANLOG"
    ( cd "$rep" && env -u GIT_CONFIG_COUNT "$@" SCANLOG="$SCANLOG" GIT_TERMINAL_PROMPT=0 git push -q origin main </dev/null >/dev/null 2>&1 )
    got=$(grep -c '^scan$' "$SCANLOG")
    [ "$got" = "$exp" ] && ok "5b $lab: $got scan(s)" || bad "5b $lab: expected $exp scans, got $got"
}
GGP=$STUB:/usr/bin:/bin
# the global ~/.gitconfig of the fake home has the hook (apply-user.sh not run here: put it in by hand), the system stand-in has the same
printf '[hook "ggscan"]\n\tevent = pre-push\n\tcommand = %s/ggshield-prepush-scan\n' "$P5" > "$W/gc-global"
scans "hook in BOTH files (global and system), normal" 1 PATH=$GGP GIT_CONFIG_GLOBAL="$W/gc-global" GIT_CONFIG_SYSTEM="$EG3"
scans "system file only, GIT_CONFIG_GLOBAL=/dev/null" 1 PATH=$GGP GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM="$EG3"
scans "system file only, HOME=/nonexistent" 1 PATH=$GGP HOME=/nonexistent GIT_CONFIG_SYSTEM="$EG3"
scans "system file only, env -i with PATH only (no HOME)" 1 -i PATH=$GGP GIT_CONFIG_SYSTEM="$EG3"
scans "global file only (system hook gone), GIT_CONFIG_NOSYSTEM=1 (the global one still scans)" 1 PATH=$GGP GIT_CONFIG_GLOBAL="$W/gc-global" GIT_CONFIG_NOSYSTEM=1
scans "LIMIT: both gone (GIT_CONFIG_NOSYSTEM=1 and GIT_CONFIG_GLOBAL=/dev/null), no forced env" 0 PATH=$GGP GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
scans "LIMIT: GIT_CONFIG_SYSTEM=/dev/null and no global, no forced env" 0 PATH=$GGP GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
fi
fi

echo "== $V: $pass PASS, $fail FAIL"
[ "$fail" -eq 0 ]
