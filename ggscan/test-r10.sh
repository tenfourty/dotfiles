#!/bin/bash
# test-r10.sh -- round 9 rows (all kept; 1i/1u now also assert GENUINE-RAN) plus round 10 rows A1-A3, B, C, E, F1-F3 and round 11 rows N1 (= row C, new text) and N2a, N2b. No sudo; scratch prefix, fake home (same inputs as test-r8.sh).
#   bash test-r10.sh r9 [WORKDIR]    against the round-9 snapshot (~/.local/share/ggshield-hooks-src.r9): the round-10 rows MUST FAIL
#   bash test-r10.sh r10 [WORKDIR]   against this tree: all PASS
#   bash test-r10.sh r10snap [WORKDIR]  against the round-10 snapshot (~/.local/share/ggshield-hooks-src.r10): the round-11 rows C, N2a, N2b MUST FAIL
#   bash test-r10.sh r11snap [WORKDIR]  against the round-11 snapshot (~/.local/share/ggshield-hooks-src.r11): the round-12 rows C (new wording and forced-folder cases), N2a (new stop message), N3 and N4 MUST FAIL (N2b passes: the unreadable case is N3)
#   bash test-r10.sh r12snap [WORKDIR]  against the round-12 snapshot (~/.local/share/ggshield-hooks-src.r12): the round-13 row L1 MUST FAIL
#   bash test-r10.sh r8 [WORKDIR]    against the round-8 snapshot: the round-9 rows marked [red-on-r8] MUST FAIL
#   bash test-r10.sh mutE|mutboot    this tree with one thing broken: mutE = old_has_scan greps the user-owned file in place (a root
#                                    grep put back): row E MUST FAIL; mutboot = bootstrap refuses everything: rows 1i 1u MUST FAIL
#   bash test-r10.sh mut48|mut210    this tree with ONE check deleted (pre-push:48 the -ef command check; install.sh:210 the -L guard on files):
#                                   rows 4b / 4c MUST FAIL (they are gap rows: they pass on r8 too, the mutant is what proves them)
# WORKDIR must not exist yet or be empty (the script never deletes anything); ONLY="1i 1u ..." runs sections.
# Rows: 1i / 1u  install.sh / uninstall.sh is a symlink to a user-owned FIFO feeding the hash and the shell different bytes [red-on-r8]
#       4a  an entry with a newline in its name, whose pieces are manifest names, is reported [red-on-r8]
#       4b  hook.ggscan.command is an existing non-scan file: the fallback still scans once (gap row; mutant mut48)
#       4c  files is an ABSOLUTE symlink to a valid copy: refused (gap row; mutant mut210)
#       4d  uninstall.sh with a FIFO where it reads the user-owned pre-push: no hang [red-on-r8]
#       L1  (round 13) undo-user.sh under LANG=fr_FR.UTF-8 with the Homebrew git and an unreadable GIT_CONFIG_SYSTEM file: refused (rc != 0), no "removed" message, says it could not be read
#       3   LIMIT (named): git -c core.hooksPath=<empty dir> -c hook.ggscan.enabled=false push = 0 scans, same class as --no-verify
V=${1:?r8, r9, r10, r10snap, r11snap, r12snap, mut48, mut210, mutE or mutboot}
SRC=$(cd "$(dirname "$0")" && pwd -P)
W=${2:-${TMPDIR:-/tmp}/ggscan-r10/t-$V}
case $V in
r8) TREE=$(cd "$SRC/../ggshield-hooks-src.r8" && pwd -P) ;;
r9) TREE=$(cd "$SRC/../ggshield-hooks-src.r9" && pwd -P) ;;
r10) TREE=$SRC ;;
r11snap) TREE=$(cd "$SRC/../ggshield-hooks-src.r11" && pwd -P) ;;
r12snap) TREE=$(cd "$SRC/../ggshield-hooks-src.r12" && pwd -P) ;;
r10snap) TREE=$(cd "$SRC/../ggshield-hooks-src.r10" && pwd -P) ;;
mut48|mut210|mutE|mutboot) TREE=$W/mut-tree ;;
*) echo "r8, r9, r10, r10snap, r11snap, r12snap, mut48, mut210, mutE or mutboot" >&2; exit 2 ;;
esac
[ "$(id -u)" -ne 0 ] || { echo "run as the user, not root" >&2; exit 2; }
mkdir -p "$W" || exit 2
case $V in
mut*) if [ ! -d "$TREE" ]; then
        # mut210 starts from the r8 snapshot: the r9 tree has a second layer (the entry count) that also refuses a symlinked files
        if [ "$V" = mut210 ]; then cp -Rp "$SRC/../ggshield-hooks-src.r8" "$TREE" || exit 2; else cp -Rp "$SRC" "$TREE" || exit 2; fi
        if [ "$V" = mutE ]; then
            sed -i '' 's|grep -q ggshield-judge.py "\$_ot/p"|grep -q ggshield-judge.py "$OLD/pre-push"|' "$TREE/uninstall.sh"
            grep -q 'judge.py "\$OLD/pre-push"' "$TREE/uninstall.sh" || { echo "mutant E not applied" >&2; exit 2; }
        elif [ "$V" = mutboot ]; then
            sed -i '' 's|exec /bin/sh "\$T/\$S"|exit 1|' "$TREE/bootstrap.txt"
            ! grep -q 'exec /bin/sh' "$TREE/bootstrap.txt" || { echo "mutant boot not applied" >&2; exit 2; }
        elif [ "$V" = mut48 ]; then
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
OLDHOME=${INPUTS:-${TMPDIR:-/tmp}/ggscan-inputs-r6}   # the path the plist.orig was built with (fixtures-r6/make-inputs.sh)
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
    if [ ! -e "$W/MARK-$row" ] && grep -q GENUINE-RAN "$d/out.log"; then ok "$row ($V) $s as a symlink to a FIFO: the attacker's bytes did not run and the genuine copy ran (rc=$RC: $(tr '\n' ' ' < "$d/out.log" | cut -c1-90))"
    else bad "$row ($V) $s as a symlink to a FIFO: attacker MARK=$([ -e "$W/MARK-$row" ] && echo present || echo absent), genuine ran=$(grep -c GENUINE-RAN "$d/out.log") (rc=$RC)"; fi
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
HKT=$W/hk-test.$$   # round 4: one rendered copy per run (render-once, but a copy left by an earlier run is never reused)
stub() { STUB5=$W/stub5; mkdir -p "$STUB5"
python3 -I - "$TREE/files/ggshield-hookchain-test.sh" "$STUB5/ggshield" <<'PYEOF'
import sys, os
s = open(sys.argv[1]).read()
a = s.index("#!/usr/bin/env python3"); b = s.index("PYEOF", a)
open(sys.argv[2], "w").write(s[a:b]); os.chmod(sys.argv[2], 0o755)
PYEOF
. "$SRC/render-test-scan.sh"; [ -d "$HKT" ] || render_hooks_copy "$TREE/files" "$HKT" "$STUB5:/usr/local/bin:/usr/bin" || exit 2   # round 3: the scan has no tool-folder override; these rows run a TEST COPY that names the stub
rep5=$W/rep9; mkdir -p "$rep5"; git init -q --bare "$rep5.git"; git init -q -b main "$rep5"
( cd "$rep5" && git config commit.gpgsign false && git config user.email t@t && git config user.name t && git remote add origin "$rep5.git" && echo base > b && git add b && git commit -q -m base --no-verify && git push -q origin main --no-verify </dev/null )
SL5=$W/scans9.log; n5=0; }
push9() { # LABEL EXPECT [git -c args] : a clean commit, push with the forced folder as core.hooksPath; count the stub's scans
    local lab=$1 exp=$2; shift 2; n5=$((n5+1))
    ( cd "$rep5" && echo "c$n5" > "c$n5.txt" && git add . && git commit -q -m "c$n5" --no-verify ) </dev/null
    : > "$SL5"
    ( cd "$rep5" && env -i PATH="$STUB5:/opt/homebrew/bin:/usr/bin:/bin" HOME=/nonexistent SCANLOG="$SL5" GIT_TERMINAL_PROMPT=0 GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null \
        GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="$HKT" git "$@" push -q origin main </dev/null >/dev/null 2>&1 )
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

# ---------------- round 10 rows ----------------
REALSYS=/opt/homebrew/etc/gitconfig
REALSHA=$([ -f "$REALSYS" ] && sha "$REALSYS" || echo none)
BREW=/opt/homebrew/bin/git
sysgc_row_setup() { SG=$W/sysgc-$1; printf '[credential]\n\thelper = osxkeychain\n' > "$SG"; }
# round 29: a scratch file standing in for the root-owned /etc/gitconfig (install.sh's block: event and command), and the option that names it (only a tree whose apply-user.sh knows it gets it,
# so the same rows run against an older tree and fail there)
etc_scratch() { ETCSC=$W/etcgc-$1; printf '# BEGIN ggshield-prepush\n[hook "ggscan"]\n\tevent = pre-push\n\tcommand = %s/ggshield-prepush-scan\n# END ggshield-prepush\n' "$2" > "$ETCSC"
    ETCOPT=; ! grep -q -- '--etc-gitconfig' "$TREE/apply-user.sh" || ETCOPT="--etc-gitconfig $ETCSC"; }
# one push with a given git, HOME gone, NO forced folder, system config = $SG ; prints the number of scans, and sets PRC to git's rc
push10() { # GIT SYSFILE : returns scans in $got10
    local g=$1 sf=$2; n5=$((n5+1))
    ( cd "$rep5" && echo "${PUSHBODY:-d$n5}" > "d$n5.txt" && git add . && git commit -q -m "d$n5" --no-verify ) </dev/null
    : > "$SL5"
    local ea=() ga=() x; for x in "${@:3}"; do case $x in GIT_CONFIG_*) ea+=("$x") ;; *) ga+=("$x") ;; esac; done
    ( cd "$rep5" && env -i PATH="$STUB5:/usr/bin:/bin" HOME=/nonexistent SCANLOG="$SL5" GIT_TERMINAL_PROMPT=0 GIT_CONFIG_SYSTEM="$sf" GIT_CONFIG_GLOBAL=/dev/null ${ea[@]+"${ea[@]}"} "$g" ${ga[@]+"${ga[@]}"} push -q origin main </dev/null >/dev/null 2>&1 ); PRC=$?
    got10=$(grep -c '^scan$' "$SL5")
}
if want A1 || want A2 || want A3 || want C || want B; then stub; fi
if want A1; then   # A: apply-user writes the hook into the Homebrew git's own system config (a scratch file via GIT_CONFIG_SYSTEM) and the no-HOME check finds it
mkhome hA1; sysgc_row_setup A1; PFX=$W/none/ggshield-git-hooks; etc_scratch A1 "$STUB5"
sh "$TREE/apply-user.sh" --prefix "$STUB5" --home "$H" --no-launchctl --system-gits "$BREW" --git-env GIT_CONFIG_SYSTEM="$SG" $ETCOPT >"$W/A1.log" 2>&1; RC=$?
push10 "$BREW" "$SG"
# the scan command in the config is the stub dir's prefix path; make it a real scan: point --prefix at a dir whose ggshield-prepush-scan is the real one
# round 27 (10 Dec 2026): apply-user writes NEITHER hook.ggscan.event nor hook.ggscan.command into the system file (the event alone made receive-pack abort); both are forced by the environment
if [ "$RC" -eq 0 ] && ! grep -q 'ggscan' "$SG" && grep -q 'osxkeychain' "$SG" && grep -q "hook.ggscan.command comes from $ETCSC only (root-owned), once" "$W/A1.log" && grep -q "hook.ggscan.event comes from $ETCSC only (root-owned), once" "$W/A1.log" && ! grep -q WARNING "$W/A1.log" \
   && [ "$(env -i PATH=/usr/bin:/bin HOME=/nonexistent GIT_CONFIG_SYSTEM="$SG" $BREW config --show-origin --get-all hook.ggscan.event | grep -c "^file:$SG")" = 0 ] \
   && [ "$(git config --file "$SG" --get-all include.path)" = "$ETCSC" ] \
   && [ "$REALSHA" = "$([ -f "$REALSYS" ] && sha "$REALSYS" || echo none)" ]; then ok "A1 ($V) apply-user --system-gits leaves neither the event nor the command in the git's own system file (round 27; credential line kept) but one include of the root-owned /etc/gitconfig (round 29), from which the env -i HOME=/nonexistent check reads each key once, the real $REALSYS unchanged"
else bad "A1 ($V) system-gits write/check (rc=$RC: $(tr '\n' ' ' < "$W/A1.log" | cut -c1-140))"; fi
fi
if want A2; then   # A: the point of it: with HOME gone and no forced folder, Homebrew git (own system file only) runs the scan
mkhome hA2; sysgc_row_setup A2; mkdir -p "$W/a2prefix"; printf '#!/bin/sh\necho scan >> "$SCANLOG"\nexit 0\n' > "$W/a2prefix/ggshield-prepush-scan"; chmod 755 "$W/a2prefix/ggshield-prepush-scan"; etc_scratch A2 "$W/a2prefix"
sh "$TREE/apply-user.sh" --prefix "$W/a2prefix" --home "$H" --no-launchctl --system-gits "$BREW" --git-env GIT_CONFIG_SYSTEM="$SG" $ETCOPT >"$W/A2.log" 2>&1; RC=$?
push10 "$BREW" "$SG"
# round 29 (10 Dec 2026, security's blocker): the system file holds neither key (round 27) but includes the root-owned /etc/gitconfig, which holds both, so a Homebrew git with HOME gone
# and NO forced env runs the scan ONCE (round 27 had 0 scans and rc 0 here: a silent push; that is red on 0e0cb22). Named limit that remains: a git that does not read this system file at all.
if [ "$RC" -eq 0 ] && [ "$got10" = 1 ] && [ "$PRC" -eq 0 ]; then ok "A2 ($V) Homebrew git, HOME gone, no forced env, only its own system file (no keys, an include of /etc/gitconfig): ONE scan, push rc=$PRC"
else bad "A2 ($V) Homebrew git push with only the system file: $got10 scan(s) (want 1), push rc=$PRC (apply rc=$RC; $(tr '\n' ' ' < "$W/A2.log" | cut -c1-100))"; fi
# round 30 (nit): the planted-secret twin of A2. The scan here is a stub that reads the ref line git hands it and refuses (exit 1) when the pushed commit holds the marker; the push must be refused
# after ONE scan and the bare remote's main must not move.
mkhome hA2s; sysgc_row_setup A2s; mkdir -p "$W/a2sprefix"
printf '#!/bin/sh\necho scan >> "$SCANLOG"\nwhile read -r lr ls rr rs; do git show "$ls" 2>/dev/null | grep -q PLANTED-SECRET-MARKER && { echo "ggscan stub: the push is refused" >&2; exit 1; }; done\nexit 0\n' > "$W/a2sprefix/ggshield-prepush-scan"; chmod 755 "$W/a2sprefix/ggshield-prepush-scan"; etc_scratch A2s "$W/a2sprefix"
sh "$TREE/apply-user.sh" --prefix "$W/a2sprefix" --home "$H" --no-launchctl --system-gits "$BREW" --git-env GIT_CONFIG_SYSTEM="$SG" $ETCOPT >"$W/A2s.log" 2>&1; RC=$?
REMB=$(git --git-dir="$rep5.git" rev-parse main)
PUSHBODY="PLANTED-SECRET-MARKER a2" push10 "$BREW" "$SG"; REMA=$(git --git-dir="$rep5.git" rev-parse main)
( cd "$rep5" && git reset -q --hard origin/main ) </dev/null
if [ "$RC" -eq 0 ] && [ "$got10" = 1 ] && [ "$PRC" -ne 0 ] && [ "$REMB" = "$REMA" ]; then ok "A2S ($V) the same setup with a planted secret in the pushed commit: ONE scan, push refused (rc=$PRC), the remote's main unchanged"
else bad "A2S ($V) planted secret, Homebrew git, system file only: $got10 scan(s) (want 1), push rc=$PRC (want != 0), remote main $([ "$REMB" = "$REMA" ] && echo unchanged || echo MOVED) (apply rc=$RC)"; fi
fi
if want A3; then   # A: undo removes it (the rest kept); a git whose system config is not read back only WARNS (rc 0)
mkhome hA3; sysgc_row_setup A3; etc_scratch A3 "$W/a2prefix"
sh "$TREE/apply-user.sh" --prefix "$W/a2prefix" --home "$H" --no-launchctl --system-gits "$BREW" --git-env GIT_CONFIG_SYSTEM="$SG" $ETCOPT >"$W/A3a.log" 2>&1
git config --file "$SG" hook.ggscan.event pre-push   # round 27: apply leaves nothing in the file; put back the event an earlier install wrote, so the undo has something to remove
had=$(grep -c ggscan "$SG")
sh "$TREE/undo-user.sh" --prefix "$W/a2prefix" --home "$H" --no-launchctl --system-gits "$BREW" --git-env GIT_CONFIG_SYSTEM="$SG" ${ETCOPT:+--etc-gitconfig "$ETCSC"} >"$W/A3b.log" 2>&1; URC=$?
printf '#!/bin/sh\nexit 0\n' > "$W/fakegit"; chmod 755 "$W/fakegit"
mkhome hA3w; sh "$TREE/apply-user.sh" --prefix "$W/a2prefix" --home "$H" --no-launchctl --system-gits "$W/fakegit" >"$W/A3c.log" 2>&1; WRC=$?
if [ "$had" -ge 1 ] && [ "$URC" -eq 0 ] && ! grep -q ggscan "$SG" && ! grep -q include "$SG" && grep -q osxkeychain "$SG" && [ "$WRC" -eq 0 ] && grep -q 'WARNING: .*fakegit: with the forced environment' "$W/A3c.log"; then ok "A3 ($V) undo-user removes hook.ggscan from the system file (credential kept); a git that does not read it back gives a WARNING and rc 0"
else bad "A3 ($V) undo/warn (had=$had undo rc=$URC warn rc=$WRC: $(tr '\n' ' ' < "$W/A3c.log" | cut -c1-100))"; fi
fi
if want C; then   # C: the header text parses and each clause is true for both gits
H1=$(sed -n '1,48p' "$TREE/install.sh")
mkdir -p "$W/cprefix"; printf '#!/bin/sh\necho scan >> "$SCANLOG"\nexit 0\n' > "$W/cprefix/ggshield-prepush-scan"; chmod 755 "$W/cprefix/ggshield-prepush-scan"
mkdir -p "$W/forced.d"; printf '#!/bin/sh\ncat >/dev/null\necho scan >> "$SCANLOG"\nexit 0\n' > "$W/forced.d/pre-push"; chmod 755 "$W/forced.d/pre-push"
SGC=$W/sysgc-C; printf '[hook "ggscan"]\n\tevent = pre-push\n\tcommand = %s\n' "$W/cprefix/ggshield-prepush-scan" > "$SGC"; : > "$W/emptysys"
res=""; okc=1
for g in $BREW /usr/bin/git; do
  push10 "$g" "$SGC"; [ "$got10" = 1 ] || { okc=0; res="$res base($g)=$got10"; }                                   # baseline: 1 scan
  push10 "$g" "$SGC" -c core.hooksPath="$W/emptysys.d" -c hook.ggscan.command=/usr/bin/true; [ "$got10" = 0 ] || { okc=0; res="$res -c($g)=$got10"; }   # -c class
  push10 "$g" "$W/emptysys"; [ "$got10" = 0 ] || { okc=0; res="$res sysfile-override($g)=$got10"; }              # GIT_CONFIG_SYSTEM=<other file> hides it
  push10 "$g" "$SGC" GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=hook.ggscan.enabled GIT_CONFIG_VALUE_0=false; [ "$got10" = 0 ] || { okc=0; res="$res GIT_CONFIG_*($g)=$got10"; }
  # round 12 (finding 1): with the FORCED folder present (GIT_CONFIG_COUNT entry 0 = core.hooksPath=<folder with a scanning pre-push>), -c and a later GIT_CONFIG_KEY_n entry still win
  push10 "$g" "$SGC" GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="$W/forced.d"; [ "$got10" = 2 ] || { okc=0; res="$res forced-base($g)=$got10"; }   # control: hook + forced folder = 2
  push10 "$g" "$SGC" GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="$W/forced.d" -c hook.ggscan.enabled=false; [ "$got10" = 1 ] || { okc=0; res="$res forced-hookonly($g)=$got10"; }   # control: the folder still scans once
  push10 "$g" "$SGC" GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="$W/forced.d" -c core.hooksPath="$W/emptysys.d" -c hook.ggscan.enabled=false; [ "$got10" = 0 ] || { okc=0; res="$res forced+-c($g)=$got10"; }
  push10 "$g" "$SGC" GIT_CONFIG_COUNT=3 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="$W/forced.d" GIT_CONFIG_KEY_1=core.hooksPath GIT_CONFIG_VALUE_1="$W/emptysys.d" GIT_CONFIG_KEY_2=hook.ggscan.enabled GIT_CONFIG_VALUE_2=false; [ "$got10" = 0 ] || { okc=0; res="$res forced+later-KEY_n($g)=$got10"; }
  git -C "$rep5" config hook.ggscan.enabled false; push10 "$g" "$SGC"; git -C "$rep5" config --unset hook.ggscan.enabled   # round 11 (N1): the repo's OWN config hides it too
  [ "$got10" = 0 ] || { okc=0; res="$res repo-local($g)=$got10"; }
done
if [ "$okc" = 1 ] && printf '%s\n' "$H1" | grep -qF '`-c` or a later `GIT_CONFIG_*` entry, always (they beat the forced folder' && printf '%s\n' "$H1" | grep -qF 'the repo'"'"'s own config or its includes, when the forced folder is absent' && ! printf '%s\n' "$H1" | grep -q 'any config override of core.hooksPath or hook.ggscan.\* when the forced folder is absent' && printf '%s\n' "$H1" | grep -q "the repo's own" && printf '%s\n' "$H1" | grep -q 'ACCIDENTAL loss of HOME' && ! printf '%s\n' "$H1" | grep -q 'both gone' && ! printf '%s\n' "$H1" | grep -q 'so only'; then ok "C/N1 ($V) named limits: header names any config override (-c, GIT_CONFIG_*, the repo's own config), no 'only' for Apple git, and the user-owned Homebrew file; each clause measured for Homebrew and Apple git (1 scan baseline, 0 under -c, GIT_CONFIG_SYSTEM override, GIT_CONFIG_* override, repo-local override)"
else bad "C ($V) named limits (behaviour:$okc$res; header text: any-config-override=$(printf '%s\n' "$H1" | grep -c 'always (they beat the forced folder'), 'so only'=$(printf '%s\n' "$H1" | grep -c 'so only'))"; fi
fi
if want B; then   # B: the interrupt comment's two claims: refuses where hook.ggscan.command is visible, unscanned where only the forced core.hooksPath names the folder
SGB=$W/sysgc-B; printf '[hook "ggscan"]\n\tevent = pre-push\n\tcommand = %s/no-such-prefix/ggshield-prepush-scan\n' "$W" > "$SGB"
okb=1; resb=""
for g in $BREW /usr/bin/git; do
  push10 "$g" "$SGB"; { [ "$PRC" -ne 0 ] && [ "$got10" = 0 ]; } || { okb=0; resb="$resb visible($g)=rc$PRC"; }
  : > "$W/emptysys"
  push10 "$g" "$W/emptysys" GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="$W/no-such-prefix"; { [ "$PRC" -eq 0 ] && [ "$got10" = 0 ]; } || { okb=0; resb="$resb forced-only($g)=rc$PRC,scans$got10"; }
done
if [ "$okb" = 1 ] && sed -n '/An interrupt between these two mv/,/Re-running install.sh repairs it/p' "$TREE/install.sh" | grep -q 'UNSCANNED' ; then ok "B ($V) interrupt comment: missing PREFIX refuses the push where the config hook is visible (both gits), goes out unscanned where only the forced core.hooksPath names it (both gits); the comment says so"
else bad "B ($V) interrupt comment (behaviour:$okb$resb; text has UNSCANNED: $(sed -n '/An interrupt between these two mv/,/repairs it/p' "$TREE/install.sh" | grep -c UNSCANNED))"; fi
fi

# N2 (round 11): the removal of hook.ggscan from a git's system file is CHECKED, and uninstall.sh stops before it removes PREFIX
n2_setup() { # ROW : fake home $H, a copy $A, a prefix $P with the files, the user-owned folder $OLD with the scanning pre-push
    mkhome h$1; copytree t$1; P=$W/p$1/ggshield-git-hooks; mkdir -p "$P"; cp -Rp "$A/files/." "$P/"
    OLD="$H/Library/Application Support/ggshield/git-hooks"; mkdir -p "$OLD"; cp -p "$TREE/r6/pre-push" "$OLD/pre-push"; chmod 700 "$OLD/pre-push"; }
if want N2a; then   # a leftover gitconfig.lock: undo-user fails, the section is still there, uninstall keeps PREFIX; without the lock it removes both
n2_setup N2a; sysgc_row_setup N2a
sh "$TREE/apply-user.sh" --prefix "$P" --home "$H" --no-launchctl --system-gits "$BREW" --git-env GIT_CONFIG_SYSTEM="$SG" >"$W/N2a-apply.log" 2>&1
git config --file "$SG" hook.ggscan.event pre-push   # round 27: apply leaves nothing in the file; put back the event an earlier install wrote
had=$(grep -c ggscan "$SG"); : > "$SG.lock"
sh "$TREE/undo-user.sh" --prefix "$P" --home "$H" --no-launchctl --system-gits "$BREW" --git-env GIT_CONFIG_SYSTEM="$SG" >"$W/N2a-undo.log" 2>&1; URC=$?
env HOME="$H" timeout 120 /bin/sh "$A/uninstall.sh" --prefix "$P" --home "$H" --system-gits "$BREW" --git-env GIT_CONFIG_SYSTEM="$SG" >"$W/N2a.log" 2>&1 </dev/null; RC=$?
still=$(grep -c ggscan "$SG"); kept=$([ -d "$P" ] && echo 1 || echo 0); rm -f "$SG.lock"
env HOME="$H" timeout 120 /bin/sh "$A/uninstall.sh" --prefix "$P" --home "$H" --system-gits "$BREW" --git-env GIT_CONFIG_SYSTEM="$SG" >"$W/N2a2.log" 2>&1 </dev/null; RC2=$?
if [ "$had" -ge 1 ] && [ "$URC" -ne 0 ] && grep -q 'STILL in the system config' "$W/N2a-undo.log" && ! grep -q 'removed from the system config' "$W/N2a-undo.log" \
   && [ "$RC" -eq 1 ] && [ "$still" -ge 1 ] && [ "$kept" = 1 ] && grep -q 'undo-user.sh failed; stopping' "$W/N2a.log" && grep -q 'ALREADY point at the old folder' "$W/N2a.log" && grep -q 'run uninstall.sh again' "$W/N2a.log" \
   && [ "$RC2" -eq 0 ] && [ ! -e "$P" ] && ! grep -q ggscan "$SG" && grep -q osxkeychain "$SG"; then ok "N2a ($V) a leftover gitconfig.lock: undo-user exits 1 and does not say removed, uninstall exits 1 and keeps PREFIX; with the lock gone the same uninstall removes the section and PREFIX"
else bad "N2a ($V) lock (had=$had undo rc=$URC uninstall rc=$RC still=$still prefix kept=$kept; rerun rc=$RC2 prefix gone=$([ -e "$P" ] && echo no || echo yes); $(tr '\n' ' ' < "$W/N2a.log" | cut -c1-120))"; fi
fi
if want N2b; then   # a missing git binary whose system file (BIN/../etc/gitconfig) still holds the section: reported and refused; no file, or no section: rc 0
n2_setup N2b; FB=$W/n2b/bin/git; mkdir -p "$W/n2b/etc" "$W/n2c/etc"
printf '[credential]\n\thelper = osxkeychain\n' > "$W/n2c/etc/gitconfig"; cp -p "$W/n2c/etc/gitconfig" "$W/n2b/etc/gitconfig"
git config --file "$W/n2b/etc/gitconfig" hook.ggscan.event pre-push; git config --file "$W/n2b/etc/gitconfig" hook.ggscan.command /x/ggshield-prepush-scan
sh "$TREE/undo-user.sh" --prefix "$P" --home "$H" --no-launchctl --system-gits "$FB" >"$W/N2b-undo.log" 2>&1; URC=$?
env HOME="$H" timeout 120 /bin/sh "$A/uninstall.sh" --prefix "$P" --home "$H" --system-gits "$FB" >"$W/N2b.log" 2>&1 </dev/null; RC=$?
kept=$([ -d "$P" ] && echo 1 || echo 0)
sh "$TREE/undo-user.sh" --prefix "$P" --home "$H" --no-launchctl --system-gits "$W/n2c/bin/git $W/n2d/bin/git" >"$W/N2b-ctl.log" 2>&1; CRC=$?   # control: a missing git with a section-free file, and with no file at all
if [ "$URC" -ne 0 ] && grep -q "n2b/bin/git is missing but its system config $W/n2b/etc/gitconfig still holds hook.ggscan" "$W/N2b-undo.log" && grep -q ggscan "$W/n2b/etc/gitconfig" \
   && [ "$RC" -eq 1 ] && [ "$kept" = 1 ] && [ "$CRC" -eq 0 ]; then ok "N2b ($V) a missing git whose system file still holds the section: undo-user reports it and exits 1, uninstall keeps PREFIX; a missing git with a clean or absent system file is fine (rc 0)"
else bad "N2b ($V) missing git (undo rc=$URC uninstall rc=$RC prefix kept=$kept control rc=$CRC; $(tr '\n' ' ' < "$W/N2b-undo.log" | cut -c1-120))"; fi
fi

if want N2e; then   # round 2 (5 Dec 2026, security): a missing git whose system file holds ONLY hook.ggscan.event (the command is forced by env since round 8) is not clean: git 2.56 then refuses every push
n2_setup N2e; mkdir -p "$W/n2e/etc"
printf '[credential]\n\thelper = osxkeychain\n' > "$W/n2e/etc/gitconfig"; git config --file "$W/n2e/etc/gitconfig" hook.ggscan.event pre-push
sh "$TREE/undo-user.sh" --prefix "$P" --home "$H" --no-launchctl --system-gits "$W/n2e/bin/git" >"$W/N2e-undo.log" 2>&1; URC=$?
if [ "$URC" -eq 1 ] && grep -q "n2e/bin/git is missing but its system config $W/n2e/etc/gitconfig still holds hook.ggscan.command or hook.ggscan.event" "$W/N2e-undo.log"; then ok "N2e ($V) a missing git whose system file holds only hook.ggscan.event: undo-user reports it and exits 1 (not clean)"
else bad "N2e ($V) event-only system file (undo rc=$URC; $(tr '\n' ' ' < "$W/N2e-undo.log" | cut -c1-160))"; fi
fi

if want U1; then   # round 2 (5 Dec 2026, security nit): uninstall.sh unloads the hourly drift agent and renames its plist; a failed unload only warns
for mode in ok notloaded fail; do
n2_setup U1$mode; DPL=$H/Library/LaunchAgents/dev.runcove.ggshield-hooks-drift.plist; printf '<plist/>\n' > "$DPL"
case $mode in ok) rc=0 ;; notloaded) rc=113 ;; fail) rc=5 ;; esac
printf '#!/bin/sh\necho "$@" >> "%s/lctl-%s.log"\nexit %s\n' "$W" "$mode" "$rc" > "$W/lctl-$mode"; chmod 755 "$W/lctl-$mode"
env HOME="$H" timeout 120 /bin/sh "$A/uninstall.sh" --prefix "$P" --home "$H" --launchctl "$W/lctl-$mode" >"$W/U1$mode.log" 2>&1 </dev/null; URC=$?
want_arg="bootout gui/$(id -u)/dev.runcove.ggshield-hooks-drift"
case $mode in
ok) m='is unloaded' ;; notloaded) m='was not loaded' ;; fail) m='WARNING: could not unload' ;; esac
if [ "$URC" -eq 0 ] && [ "$(cat "$W/lctl-$mode.log" 2>/dev/null)" = "$want_arg" ] && grep -q "$m" "$W/U1$mode.log" && [ ! -e "$DPL" ] && [ -f "$DPL.removed-by-uninstall" ] && [ ! -e "$P" ]; then ok "U1 ($V) uninstall.sh boots out the drift agent (launchctl $mode), renames its plist, still removes PREFIX (rc 0)"
else bad "U1 ($V) drift agent, launchctl $mode (uninstall rc=$URC; call=[$(cat "$W/lctl-$mode.log" 2>/dev/null)]; plist kept=$([ -e "$DPL" ] && echo yes || echo no); renamed=$([ -f "$DPL.removed-by-uninstall" ] && echo yes || echo no); prefix gone=$([ -e "$P" ] && echo no || echo yes); $(tr '\n' ' ' < "$W/U1$mode.log" | cut -c1-160))"; fi
done
fi

if want N3; then   # round 12 (nit 3): a missing git whose system file exists but cannot be read (rc other than 0/1): refused, with its own message
n2_setup N3; mkdir -p "$W/n3/etc"; printf '[credential]\n\thelper = osxkeychain\n' > "$W/n3/etc/gitconfig"; chmod 000 "$W/n3/etc/gitconfig"
sh "$TREE/undo-user.sh" --prefix "$P" --home "$H" --no-launchctl --system-gits "$W/n3/bin/git" >"$W/N3-undo.log" 2>&1; URC=$?; chmod 600 "$W/n3/etc/gitconfig"
if [ "$URC" -eq 1 ] && grep -q 'could not be read (check rc [0-9]*;' "$W/N3-undo.log" && ! grep -q 'still holds hook.ggscan' "$W/N3-undo.log"; then ok "N3 ($V) a missing git whose system file cannot be read: undo-user refuses (rc 1) and says it could not be read, not that it holds the section"
else bad "N3 ($V) unreadable system file (undo rc=$URC; $(tr '\n' ' ' < "$W/N3-undo.log" | cut -c1-160))"; fi
fi
if want N4; then   # round 12 (finding 4): a --etc-gitconfig not owned by the expected owner that still holds the block stops uninstall before anything is removed
n2_setup N4; EG=$W/n4-gitconfig; BM='# BEGIN ggshield-prepush (install.sh round 8, 21 Nov 2026; removed by uninstall.sh)'
printf '[credential]\n\thelper = osxkeychain\n%s\n[hook "ggscan"]\n\tcommand = /x\n# END ggshield-prepush\n' "$BM" > "$EG"; cp -p "$EG" "$EG.orig"
env HOME="$H" timeout 120 /bin/sh "$A/uninstall.sh" --prefix "$P" --home "$H" --etc-gitconfig "$EG" --etc-uid 0 >"$W/N4.log" 2>&1 </dev/null; RC=$?
kept=$([ -d "$P" ] && echo 1 || echo 0); same=$(cmp -s "$EG" "$EG.orig" && echo 1 || echo 0); unch=$(cmp -s "$H/.gitconfig" "$OLDHOME/gitconfig.orig" && echo 1 || echo 0)
# controls: the same file without --etc-uid (test mode, the old behaviour) is cleaned and PREFIX goes; a foreign file WITHOUT the block is left alone and PREFIX goes
n2_setup N4b; env HOME="$H" timeout 120 /bin/sh "$A/uninstall.sh" --prefix "$P" --home "$H" --etc-gitconfig "$EG" >"$W/N4b.log" 2>&1 </dev/null; RC2=$?; gone2=$([ -e "$P" ] && echo 0 || echo 1)
n2_setup N4c; printf '[credential]\n\thelper = osxkeychain\n' > "$EG.c"; env HOME="$H" timeout 120 /bin/sh "$A/uninstall.sh" --prefix "$P" --home "$H" --etc-gitconfig "$EG.c" --etc-uid 0 >"$W/N4c.log" 2>&1 </dev/null; RC3=$?; gone3=$([ -e "$P" ] && echo 0 || echo 1)
if [ "$RC" -eq 1 ] && [ "$kept" = 1 ] && [ "$same" = 1 ] && grep -q 'is not owned by uid 0 but still holds the ggshield block' "$W/N4.log" && ! grep -q '== undo of the user config' "$W/N4.log" \
   && [ "$RC2" -eq 0 ] && [ "$gone2" = 1 ] && ! grep -q 'BEGIN ggshield-prepush' "$EG" && [ "$RC3" -eq 0 ] && [ "$gone3" = 1 ]; then ok "N4 ($V) a non-owner /etc/gitconfig that still holds the block: uninstall exits 1 before anything changes, PREFIX and the file kept; controls (no --etc-uid; foreign file without the block) finish rc 0"
else bad "N4 ($V) foreign etc gitconfig (rc=$RC kept=$kept file same=$same; control rc=$RC2 gone=$gone2; no-block rc=$RC3 gone=$gone3; $(tr '\n' ' ' < "$W/N4.log" | cut -c1-140))"; fi
fi

if want L1; then   # round 13 (nit 1): git translates its "unable to access" warning (Homebrew git, fr_FR); undo-user.sh must still treat an unreadable system file as a failure
n2_setup L1; LG=/opt/homebrew/bin/git; LF=$W/l1-system-gitconfig
printf '[credential]\n\thelper = osxkeychain\n' > "$LF"; chmod 000 "$LF"
if [ -x "$LG" ]; then
env -u LC_ALL -u LC_MESSAGES -u LANGUAGE LANG=fr_FR.UTF-8 sh "$TREE/undo-user.sh" --prefix "$P" --home "$H" --no-launchctl --system-gits "$LG" --git-env "GIT_CONFIG_SYSTEM=$LF" >"$W/L1-undo.log" 2>&1 </dev/null; URC=$?
else URC=none; : > "$W/L1-undo.log"; fi
chmod 600 "$LF"
if [ "$URC" != none ] && [ "$URC" -ne 0 ] && ! grep -q 'hook.ggscan removed' "$W/L1-undo.log" && grep -q 'could not be read' "$W/L1-undo.log"; then ok "L1 ($V) LANG=fr_FR.UTF-8, Homebrew git, unreadable GIT_CONFIG_SYSTEM file: undo-user refuses (rc $URC), no \"removed\", says the file could not be read"
else bad "L1 ($V) fr_FR + unreadable system file (undo rc=$URC; $(tr '\n' ' ' < "$W/L1-undo.log" | cut -c1-200))"; fi
fi

# E: uninstall reaches old_has_scan's checked-copy read: a plain scanning pre-push, run under sh -x, shows the as-user cat into the mktemp copy and the grep ON THE COPY
if want E; then
mkhome hE; copytree tE; P=$W/pE/ggshield-git-hooks; mkdir -p "$P"; cp -Rp "$A/files/." "$P/"
OLD="$H/Library/Application Support/ggshield/git-hooks"; mkdir -p "$OLD"; cp -p "$TREE/r6/pre-push" "$OLD/pre-push"; chmod 700 "$OLD/pre-push"
env HOME="$H" timeout 120 /bin/sh -x "$A/uninstall.sh" --prefix "$P" --home "$H" >"$W/E.log" 2>&1 </dev/null; RC=$?
if grep -q '/bin/cat .*/pre-push' "$W/E.log" && grep -q 'grep -q ggshield-judge.py /private/tmp/ggshield-un\.' "$W/E.log" && ! grep -q 'grep -q ggshield-judge.py .*/git-hooks/pre-push' "$W/E.log" && [ "$RC" -eq 0 ]; then ok "E ($V) uninstall reads the user-owned pre-push through the checked copy (cat as the user into /private/tmp/ggshield-un.*, grep on the copy), rc 0"
else bad "E ($V) uninstall did not read via the checked copy (rc=$RC; cat lines: $(grep -c '/bin/cat .*/pre-push' "$W/E.log"), grep-on-copy: $(grep -c 'grep -q ggshield-judge.py /private/tmp/ggshield-un\.' "$W/E.log"))"; fi
fi

# F: bootstrap.txt size limit and bounded wait. ulimit -f (512-byte blocks) = 2 MiB so a bootstrap without a limit dies instead of filling the disk
ftree_run() { # ROW LINKTARGET-or-FIFO-mode ; sets RC, ELAPSED, LEFT
    local row=$1 d=$W/$1; mkdir -p "$d/src"; cp -p "$TREE/bootstrap.txt" "$d/"
    ls -d /private/tmp/ggshield-run.* 2>/dev/null | sort > "$d/before"
    local t0=$SECONDS
    ( ulimit -f 4096; env HOME="$d" timeout 40 /bin/sh -c "$(cat "$d/bootstrap.txt")" sh "$d/src" install.sh 0000000000000000000000000000000000000000000000000000000000000000 >"$d/out.log" 2>&1 </dev/null ); RC=$?
    ELAPSED=$((SECONDS-t0))
    ls -d /private/tmp/ggshield-run.* 2>/dev/null | sort > "$d/after"
    LEFT=$(comm -13 "$d/before" "$d/after"); for x in $LEFT; do rm -rf "$x"; done   # my own leftovers from a bootstrap that did not clean up
    LEFTN=$(printf '%s' "$LEFT" | grep -c .)
}
if want F1; then mkdir -p "$W/F1/src"; ln -s /dev/zero "$W/F1/src/install.sh"; ftree_run F1
  if [ "$RC" -eq 1 ] && [ "$LEFTN" -eq 0 ] && grep -q 'does not match the pin' "$W/F1/out.log" && ! grep -q 'limit exceeded' "$W/F1/out.log"; then ok "F1 ($V) install.sh is a link to /dev/zero: read stops at 1 MiB, pin mismatch, refused in ${ELAPSED}s, nothing left in /private/tmp"
  else bad "F1 ($V) /dev/zero link (rc=$RC, ${ELAPSED}s, leftover dirs $LEFTN; out.log: $(head -c 60 "$W/F1/out.log" | tr '\n' ' '))"; fi; fi
if want F2; then mkdir -p "$W/F2/src"; mkfifo "$W/F2/src/install.sh"; ftree_run F2
  if [ "$RC" -eq 1 ] && [ "$LEFTN" -eq 0 ] && [ "$ELAPSED" -lt 30 ] && grep -q 'does not match the pin' "$W/F2/out.log"; then ok "F2 ($V) install.sh is a FIFO with no writer: gives up after ~15 s (${ELAPSED}s), refused, nothing left"
  else bad "F2 ($V) FIFO without a writer (rc=$RC, ${ELAPSED}s; 124 = hung until the 40 s timeout; leftover dirs $LEFTN)"; fi; fi
if want F3; then mkdir -p "$W/F3/src"; mkfifo "$W/F3/src/install.sh"
  ( timeout 30 sh -c 'yes xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx > "$1"' _ "$W/F3/src/install.sh" ) </dev/null >/dev/null 2>&1 & wp=$!
  ftree_run F3; kill $wp 2>/dev/null; wait $wp 2>/dev/null
  if [ "$RC" -eq 1 ] && [ "$LEFTN" -eq 0 ] && grep -q 'does not match the pin' "$W/F3/out.log" && ! grep -q 'limit exceeded' "$W/F3/out.log"; then ok "F3 ($V) install.sh is a FIFO with an endless writer: read stops at 1 MiB, refused in ${ELAPSED}s, nothing left"
  else bad "F3 ($V) endless FIFO writer (rc=$RC, ${ELAPSED}s; out.log: $(head -c 60 "$W/F3/out.log" | tr '\n' ' '); leftover dirs $LEFTN)"; fi; fi
if [ "$REALSHA" != "$([ -f "$REALSYS" ] && sha "$REALSYS" || echo none)" ]; then bad "GUARD ($V) the real $REALSYS changed"; else ok "GUARD ($V) the real $REALSYS is byte-identical ($REALSHA)"; fi
echo "== $V: $pass PASS, $fail FAIL"
[ "$fail" -eq 0 ]
