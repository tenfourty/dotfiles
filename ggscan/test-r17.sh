#!/bin/bash
# test-r17.sh -- round 17 rows: security's six nits on r14/r16 (bead runcove-0cn27.124; designs/prepush-r15-review.md; the 24 Nov ruling on a file ggshield skipped).
#   bash test-r17.sh r17 [WORKDIR]       this tree: every row PASS
#   bash test-r17.sh r16snap [WORKDIR]   the round-16 snapshot (~/.local/share/ggshield-hooks-src.r16): rows tagged [red-on-r16] MUST FAIL
#   bash test-r17.sh mut1 .. mut6 | mut5env [WORKDIR]   this tree with ONE nit's fix put back to its r16 text: that nit's rows MUST FAIL (the others pass)
# ONLY="N1 N2i N5d N2u N3 N4 N6" runs sections. No sudo, no install on the real system; every install is --prefix into WORKDIR with a fake home.
# WORKDIR must not exist or be empty; nothing is deleted (a file made immutable for one row is released again).
#   N1  install.sh:162/:167  the ACL check reads the directory's OWN ACL (ls -lde): a directory with an extended attribute shows "@" in column 11 and hid its ACL
#   N2  install.sh / uninstall.sh  /etc/gitconfig is forced to 0644 (and root:wheel as root) AFTER it is written, and checked
#   N3  uninstall.sh  the work dir the command line made is removed on every exit, and so is a half-written temp file
#   N4  install.sh:222  the copy of the tree is size-capped (ulimit -f in a subshell), with cp -RP / cp -P as before
#   N5  install.sh:354  the read-back is `env -i git config --show-origin --get-all hook.ggscan.command`: exactly one value, from this file
#   N6  test-r8.sh row 2a / attacker.py  the row cannot pass because the attacker never ran
V=${1:?r17, r16snap, mut1..mut6 or mut5env}
SRC=$(cd "$(dirname "$0")" && pwd -P)
W=${2:-/private/tmp/qd-scratch/prepush-r17/run/t-$V}
[ "$(id -u)" -ne 0 ] || { echo "run as the user, not root" >&2; exit 2; }
mkdir -p "$W" && [ -z "$(ls -A "$W")" ] || { echo "WORKDIR $W must be empty" >&2; exit 2; }
case $V in
r17) TREE=$SRC ;;
r16snap) TREE=$(cd "$SRC/../ggshield-hooks-src.r16" && pwd -P) ;;
mut1 | mut2 | mut3 | mut4 | mut5 | mut5env | mut6)
    TREE=$W/mut-tree; mkdir "$TREE" && cp -Rp "$SRC/files" "$SRC/r6" "$SRC"/*.sh "$SRC/attacker.py" "$SRC/bootstrap.txt" "$TREE/" || exit 2
    python3 -I - "$V" "$TREE" <<'PYEOF' || { echo "mutant $V not applied" >&2; exit 2; }
import sys
v, t = sys.argv[1:3]
def cut(path, a, b, new):
    s = open(path).read()
    i = s.index(a); j = s.index(b, i) + len(b)
    assert s.count(a) == 1
    open(path, "w").write(s[:i] + new + s[j:])
def sub(path, old, new):
    s = open(path).read(); assert s.count(old) == 1, old
    open(path, "w").write(s.replace(old, new))
ins, uns = t + "/install.sh", t + "/uninstall.sh"
if v == "mut1":      # the r16 ACL check: the flag in column 11 only
    cut(ins, "            # round 17: `ls -lde`", "grep -c '^ *[0-9][0-9]*: ')\n", "            acl=$(ls -ld \"$d\" | cut -c11)\n")
    sub(ins, "            [ \"$aclflag\" = + ] && ok=0\n            [ \"$acln\" = 0 ] || ok=0\n", "            [ \"$acl\" = + ] && ok=0\n")
    sub(ins, "acl [flag $aclflag, $acln entries]", "acl-flag [$acl]")
elif v == "mut2":    # no forcing after the write (install.sh and uninstall.sh)
    cut(ins, "    if ! etc_force \"$f\"; then", "        return 1\n    fi\n", "")
    sub(ins, "        etc_force \"$f\" 2>/dev/null\n", "")
    cut(uns, "            # Round 17: after the write the file is forced", "stopping before $PREFIX is removed\" >&2; exit 1; }\n", "")
elif v == "mut3":    # no cleanup trap in uninstall.sh
    sub(uns, "trap cleanup EXIT\n", "")
elif v == "mut4":    # no size cap on the copy
    sub(ins, "( ulimit -f 2048 && cp -RP \"$FROM/files\" \"$WORK/files\" && cp -P \"$FROM/apply-user.sh\" \"$WORK/apply-user.sh\" )",
        "cp -RP \"$FROM/files\" \"$WORK/files\" && cp -P \"$FROM/apply-user.sh\" \"$WORK/apply-user.sh\"")
elif v == "mut5":    # the r16 read-back: --file, --get
    sub(ins, "/usr/bin/env -i GIT_CONFIG_GLOBAL=/dev/null ${_sys:+GIT_CONFIG_SYSTEM=$_sys} /usr/bin/git config --show-origin --get-all hook.ggscan.command",
        "/usr/bin/git config --file \"$f\" --get hook.ggscan.command")
    sub(ins, "want=$(printf 'file:%s\\t%s' \"$f\" \"$PREFIX/ggshield-prepush-scan\")", "want=$PREFIX/ggshield-prepush-scan")
elif v == "mut5env": # the same read-back without the clean environment
    sub(ins, "/usr/bin/env -i GIT_CONFIG_GLOBAL=/dev/null", "/usr/bin/env GIT_CONFIG_GLOBAL=/dev/null")
elif v == "mut6":    # the attacker writes no marker, and row 2a is the r16 one
    sub(t + "/attacker.py", 'open(marker + ".attacker-ran", "w").write("rewrote %s\\n" % target)', "pass")
    cut(t + "/test-r8.sh", "if [ ! -e \"$MARK.attacker-ran\" ]", "(finding 2 reproduced)\"; fi",
        "if [ ! -e \"$MARK\" ]; then ok \"2a ($V) the rewritten tail did not run\"; else bad \"2a ($V) the attacker's rewritten tail RAN as the victim shell (finding 2 reproduced)\"; fi")
PYEOF
    ;;
*) echo "r17, r16snap, mut1..mut6 or mut5env" >&2; exit 2 ;;
esac
pass=0; fail=0
ok() { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
ONLY=${ONLY:-}
want() { [ -z "$ONLY" ] || case " $ONLY " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }
row() { local r=$1 t=$2 d=$3; shift 3; if "$@"; then ok "$r [$t] ($V) $d"; else bad "$r [$t] ($V) $d"; fi; }
sha() { shasum -a 256 < "$1" | cut -d' ' -f1; }
export PATH=/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin
# ---- fixtures (the fake-home inputs are the read-only copies test-r8.sh makes of the live r6-shaped files)
OLDHOME=${INPUTS:-/tmp/qd-scratch/ggscan/inputs-r6}   # the path the plist.orig was built with (fixtures-r6/make-inputs.sh)
[ -f "$OLDHOME/zshenv.orig" ] || sh "$SRC/fixtures-r6/make-inputs.sh" "$OLDHOME" || { echo "cannot build the fake home inputs in $OLDHOME" >&2; exit 2; }
mkhome() { H=$W/$1; mkdir -p "$H/Library/LaunchAgents" "$H/Library/Application Support/ggshield"
    cp -p "$OLDHOME/zshenv.orig" "$H/.zshenv"; sed "s|$OLDHOME/fakehome|$H|g" "$OLDHOME/plist.orig" > "$H/Library/LaunchAgents/dev.runcove.git-hookspath.plist"; cp -p "$OLDHOME/gitconfig.orig" "$H/.gitconfig"; }
copytree() { A=$W/$1; mkdir -p "$A"; cp -Rp "$TREE/files" "$TREE/install.sh" "$TREE/apply-user.sh" "$TREE/uninstall.sh" "$TREE/undo-user.sh" "$TREE/r6" "$A/"
    for f in bootstrap.txt make-command.sh attacker.py; do [ -f "$TREE/$f" ] && cp -p "$TREE/$f" "$A/"; done; }
BM='# BEGIN ggshield-prepush (install.sh round 8, 21 Nov 2026; removed by uninstall.sh)'
EM='# END ggshield-prepush'
# a prefix, a fake home and a user-owned scanning pre-push, as test-r10.sh's n2_setup builds them (uninstall rows need no install)
un_setup() { mkhome h$1; copytree t$1; P=$W/p$1/ggshield-git-hooks; mkdir -p "$P"; cp -Rp "$A/files/." "$P/"
    OLD="$H/Library/Application Support/ggshield/git-hooks"; mkdir -p "$OLD"; cp -p "$TREE/r6/pre-push" "$OLD/pre-push"; chmod 700 "$OLD/pre-push"; }
mode_of() { stat -f %Sp "$1"; }
# line number of the first line of a trace matching a fixed-string prefix, 0 if none
lineof() { grep -n -F -- "$1" "$2" | head -1 | cut -d: -f1; }

# ================= N1: the ACL of the directory itself
if want N1; then
mkdir -p "$W/n1/d-acl-xattr" "$W/n1/d-xattr" "$W/n1/d-plain"
xattr -w x y "$W/n1/d-acl-xattr" && chmod +a "everyone allow add_file" "$W/n1/d-acl-xattr" && xattr -w x y "$W/n1/d-xattr" || { echo "N1 fixture" >&2; exit 2; }
echo "     d-acl-xattr: $(ls -ld "$W/n1/d-acl-xattr" | cut -c1-11) (the flag is @, not +); ACL lines: $(ls -lde "$W/n1/d-acl-xattr" | sed 1d | wc -l | tr -d ' ')"
for d in d-acl-xattr d-xattr d-plain; do env HOME=/nonexistent sh "$TREE/install.sh" --check-only --prefix "$W/n1/$d/x/ggshield-git-hooks" > "$W/n1-$d.out" 2>&1 </dev/null; done
line() { grep -F "$W/n1/$1 " "$W/n1-$1.out" | head -1; }   # the report line of that directory
acl_seen() { line d-acl-xattr | grep -q ' 1 entries'; }
acl_none_x() { line d-xattr | grep -q ' 0 entries'; }
acl_none_p() { line d-plain | grep -q ' 0 entries'; }
acl_not_ok() { line d-acl-xattr | grep -q '^  BAD '; }
row N1-ACL-WITH-XATTR red-on-r16 "a directory with an extended attribute AND an ACL entry: the report shows the ACL entry (r16 showed only the flag @)" acl_seen
row N1-XATTR-ONLY red-on-r16 "a directory with an extended attribute and no ACL: reported with 0 ACL entries" acl_none_x
row N1-PLAIN red-on-r16 "a plain directory: reported with 0 ACL entries" acl_none_p
row N1-BAD green-both "the directory with the ACL is reported BAD (user-owned here, so this holds on r16 too; the root-owned case needs root and is inferred)" acl_not_ok
fi

# ================= N2i, N5: an install into a scratch prefix with a scratch /etc/gitconfig that is mode 0600, under sh -x, with a hostile git environment
if want N2i; then
mkhome hA; copytree tA; PA=$W/pA/ggshield-git-hooks; mkdir -p "$W/pA" "$W/etcA"; EA=$W/etcA/gitconfig
printf '[credential]\n\thelper = osxkeychain\n' > "$EA"; chmod 600 "$EA"; cp -p "$EA" "$EA.orig"
env HOME="$H" GIT_CONFIG_NOSYSTEM=1 timeout 590 sh -x "$A/install.sh" --prefix "$PA" --etc-gitconfig "$EA" --no-apply > "$W/A.out" 2> "$W/A.trace" </dev/null; RCA=$?
echo "     install A rc=$RCA; $(grep -c . "$W/A.out") lines of output; last: $(tail -1 "$W/A.out" | cut -c1-100)"
mv_l=$(lineof "+ mv -f $EA.new." "$W/A.trace"); ch_l=$(lineof "+ chmod 0644 $EA" "$W/A.trace")
echo "     trace: mv -f of the new file on line ${mv_l:-none}, chmod 0644 $EA on line ${ch_l:-none}"
a_installed() { [ "$RCA" -eq 0 ] && grep -q "$EA: hook.ggscan (pre-push" "$W/A.out" && [ -d "$PA" ]; }
a_mode() { [ "$(mode_of "$EA")" = -rw-r--r-- ]; }
a_forced_after() { [ -n "$mv_l" ] && [ -n "$ch_l" ] && [ "$ch_l" -gt "$mv_l" ]; }
a_origin() { [ "$(cd / && env -i GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM="$EA" /usr/bin/git config --show-origin --get-all hook.ggscan.command)" = "$(printf 'file:%s\t%s' "$EA" "$PA/ggshield-prepush-scan")" ]; }
a_kept() { grep -q 'osxkeychain' "$EA" && grep -qxF "$BM" "$EA"; }
row N2-INSTALL-INSTALLED green-both "the install into the scratch prefix finishes with the hook written, with GIT_CONFIG_NOSYSTEM=1 in the caller's environment (the read-back must not be hidden by it)" a_installed
row N5-CLEAN-ENV red-on-mut5env "with GIT_CONFIG_NOSYSTEM=1 in the caller's environment the read-back still sees the file (it runs under env -i)" a_installed
row N2-INSTALL-MODE green-both "the scratch /etc/gitconfig (0600 before) is -rw-r--r-- after the install" a_mode
row N2-INSTALL-ORDER red-on-r16 "the trace shows chmod 0644 on the file itself AFTER the mv -f that put it in place" a_forced_after
row N5-ORIGIN green-both "an independent clean-environment read of the file prints exactly file:<path><TAB><prefix>/ggshield-prepush-scan (the string the installer compares)" a_origin
row N2-INSTALL-KEPT green-both "the rest of the file is kept and the block is there" a_kept
fi

# ================= N5d: a second hook.ggscan.command outside the block
if want N5d; then
mkhome hB; copytree tB; PB=$W/pB/ggshield-git-hooks; mkdir -p "$W/pB" "$W/etcB"; EB=$W/etcB/gitconfig
printf '[hook "ggscan"]\n\tevent = pre-push\n\tcommand = /bin/other-scan\n' > "$EB"; chmod 644 "$EB"; cp -p "$EB" "$EB.orig"
env HOME="$H" timeout 590 sh "$A/install.sh" --prefix "$PB" --etc-gitconfig "$EB" --no-apply > "$W/B.out" 2>&1 </dev/null; RCB=$?
echo "     install B rc=$RCB; $(grep 'does not read exactly one' "$W/B.out" | cut -c1-150)"
b_refused() { [ "$RCB" -ne 0 ] && grep -q 'does not read exactly one hook.ggscan.command' "$W/B.out"; }
b_restored() { cmp -s "$EB" "$EB.orig"; }
row N5-DUPLICATE red-on-r16 "a second hook.ggscan.command in the same file (outside the block): the read-back sees two values, the install stops with the message (r16's --get saw only the last, ours, and went on)" b_refused
row N5-RESTORED red-on-r16 "and the file is back to what it was" b_restored
fi

# ================= N2u: uninstall forces the file after it writes it
if want N2u; then
un_setup U; EU=$W/etcU; printf '[credential]\n\thelper = osxkeychain\n%s\n[hook "ggscan"]\n\tcommand = /x\n%s\n' "$BM" "$EM" > "$EU"; chmod 600 "$EU"
env HOME="$H" timeout 120 sh -x "$A/uninstall.sh" --prefix "$P" --home "$H" --etc-gitconfig "$EU" > "$W/U.out" 2> "$W/U.trace" </dev/null; RCU=$?
mv_l=$(lineof "+ mv -f $EU.new." "$W/U.trace"); ch_l=$(lineof "+ chmod 0644 $EU" "$W/U.trace")
echo "     uninstall rc=$RCU; trace: mv -f on line ${mv_l:-none}, chmod 0644 $EU on line ${ch_l:-none}"
u_done() { [ "$RCU" -eq 0 ] && [ ! -e "$P" ] && ! grep -q ggscan "$EU" && grep -q osxkeychain "$EU"; }
u_mode() { [ "$(mode_of "$EU")" = -rw-r--r-- ]; }
u_after() { [ -n "$mv_l" ] && [ -n "$ch_l" ] && [ "$ch_l" -gt "$mv_l" ]; }
row N2-UNINSTALL-DONE green-both "uninstall finishes: the block is out, the rest kept, PREFIX gone" u_done
row N2-UNINSTALL-MODE green-both "the scratch /etc/gitconfig (0600 before) is -rw-r--r-- after the uninstall" u_mode
row N2-UNINSTALL-ORDER red-on-r16 "the trace shows chmod 0644 on the file itself AFTER the mv -f that put it in place" u_after
fi

# ================= N3: the work dir and temp files are removed on every exit of uninstall.sh
if want N3; then
runs() { ls -d /private/tmp/ggshield-run.* 2>/dev/null | sort; }
bootrun() { # NAME EXTRA-ARGS... : uninstall.sh through the command line's own inline text (it makes /private/tmp/ggshield-run.XXXXXX); sets RC, NEW (run dirs left behind)
    local n=$1; shift; runs > "$W/$n.before"
    env HOME="$H" timeout 120 /bin/sh -c "$(cat "$A/bootstrap.txt")" sh "$A" uninstall.sh "$(sha "$A/uninstall.sh")" --prefix "$P" --home "$H" "$@" > "$W/$n.out" 2>&1 </dev/null; RC=$?
    runs > "$W/$n.after"; NEW=$(comm -13 "$W/$n.before" "$W/$n.after" | tr '\n' ' '); }
un_setup V; EV=$W/etcV; printf '[credential]\n\thelper = osxkeychain\n%s\n[hook "ggscan"]\n\tcommand = /x\n%s\n' "$BM" "$EM" > "$EV"
bootrun N3a --etc-gitconfig "$EV"; RC3a=$RC; NEW3a=$NEW
echo "     N3a rc=$RC3a; run dirs left behind: [${NEW3a:-none}]"
row N3-DONE green-both "uninstall through the command line's text finishes rc 0" test "$RC3a" -eq 0
row N3-WORK-REMOVED red-on-r16 "no /private/tmp/ggshield-run.* folder is left behind after a successful uninstall" test -z "$NEW3a"
# an early exit AFTER the temp file exists: the target is immutable, so mv -f fails (exit 1) with ETCGC.new.PID written
un_setup W; EW=$W/etcW; printf '[credential]\n\thelper = osxkeychain\n%s\n[hook "ggscan"]\n\tcommand = /x\n%s\n' "$BM" "$EM" > "$EW"; chflags uchg "$EW"
bootrun N3b --etc-gitconfig "$EW"; RC3b=$RC; NEW3b=$NEW; chflags nouchg "$EW"
left=$(ls "$W"/etcW.new.* 2>/dev/null | tr '\n' ' ')
echo "     N3b rc=$RC3b; run dirs left: [${NEW3b:-none}]; temp files left: [${left:-none}]"
row N3-EARLY-EXIT green-both "the early exit is a real one: rc 1 (mv onto an immutable file failed)" test "$RC3b" -eq 1
row N3-EARLY-WORK red-on-r16 "after that early exit no run folder is left behind" test -z "$NEW3b"
row N3-EARLY-TMP red-on-r16 "and the half-written <file>.new.<pid> is removed" test -z "$left"
# an early exit before anything is changed (the user-owned pre-push is a folder)
un_setup X; rm -f "$OLD/pre-push"; mkdir "$OLD/pre-push"
bootrun N3c
echo "     N3c rc=$RC; run dirs left: [${NEW:-none}]"
row N3-REFUSED-WORK red-on-r16 "a refused uninstall (the user-owned pre-push is a folder, rc 1, nothing removed) leaves no run folder" test "$RC" -eq 1 -a -z "$NEW" -a -d "$P"
fi

# ================= N4: the copy of the source tree is size-capped
if want N4; then
for what in files apply; do
    mkhome h4$what; copytree t4$what; WK=$W/work4$what; mkdir -p "$WK"
    if [ "$what" = files ]; then truncate -s 64m "$A/files/ggshield-judge.py"; BIG=$WK/files/ggshield-judge.py; else truncate -s 64m "$A/apply-user.sh"; BIG=$WK/apply-user.sh; fi
    env HOME="$H" timeout 120 sh "$A/install.sh" --prefix "$W/p4$what/ggshield-git-hooks" --work "$WK" --from "$A" --no-apply > "$W/N4$what.out" 2>&1 </dev/null; RC=$?
    size=$(stat -f %z "$BIG" 2>/dev/null || echo 0)
    echo "     N4 ($what): rc=$RC; the copy of the 64 MiB sparse file is $size bytes; $(grep -c 'cannot copy the tree' "$W/N4$what.out") 'cannot copy' message"
    case $what in
    files) cp_stopped() { [ "$RC" -eq 1 ] && grep -q 'cannot copy the tree' "$W/N4files.out" && [ "$size" -le 1048576 ]; } ;;
    apply) cp_stopped() { [ "$RC" -eq 1 ] && grep -q 'cannot copy the tree' "$W/N4apply.out" && [ "$size" -le 1048576 ]; } ;;
    esac
    row "N4-CAP-$(echo $what | tr a-z A-Z)" red-on-r16 "a $what source file of 64 MiB (sparse): the copy is stopped at the cap (copy at most 1 MiB, message 'cannot copy the tree'); r16 copied all of it and left the refusal to the manifest check" cp_stopped
done
fi

# ================= N6: row 2a of test-r8.sh cannot pass vacuously
if want N6; then
# (a) the attacker, started with the text it waits for already in the log: it rewrites the script AND leaves its own marker
mkdir -p "$W/n6a"; printf 'x\n== tests against the staged folder\n' > "$W/n6a/log"; printf 'echo start\necho "install.sh: done."\n' > "$W/n6a/target.sh"
python3 -I "$TREE/attacker.py" "$W/n6a/log" '== tests against the staged folder' "$W/n6a/target.sh" "$W/n6a/MARK" 20 > "$W/n6a/out" 2>&1
att_marker() { grep -q REWRITTEN "$W/n6a/out" && grep -q "^touch $W/n6a/MARK\$" "$W/n6a/target.sh" && [ -e "$W/n6a/MARK.attacker-ran" ]; }
row N6-ATTACKER-MARKER red-on-r16 "the attacker rewrites the tail and itself writes MARK.attacker-ran" att_marker
# (b) the attacker that never gets its text writes no marker
mkdir -p "$W/n6b"; : > "$W/n6b/log"; printf 'echo "install.sh: done."\n' > "$W/n6b/target.sh"
python3 -I "$TREE/attacker.py" "$W/n6b/log" 'never appears' "$W/n6b/target.sh" "$W/n6b/MARK" 1 > "$W/n6b/out" 2>&1
att_none() { grep -q NOT-REACHED "$W/n6b/out" && [ ! -e "$W/n6b/MARK.attacker-ran" ]; }
row N6-ATTACKER-IDLE green-both "an attacker that never sees its text prints NOT-REACHED and writes no marker" att_none
# (c) test-r8.sh row 2a, run against a tree whose install stops before the long step (a tampered hook file, refused by the manifest check): the attacker
# never runs, so the row must FAIL. r16's row printed PASS here.
mkdir -p "$W/n6c"; cp -Rp "$TREE/files" "$TREE/r6" "$TREE"/*.sh "$TREE/attacker.py" "$TREE/bootstrap.txt" "$TREE/make-command.sh" "$TREE/apply-user.sh" "$W/n6c/" 2>/dev/null
echo 'echo tampered' >> "$W/n6c/files/pre-push"
ONLY=2a timeout 300 bash "$W/n6c/test-r8.sh" r8 "$W/n6c-run" > "$W/n6c.out" 2>&1 </dev/null; RC6=$?
echo "     N6c: test-r8.sh 2a against a tree whose install refuses early: rc=$RC6; $(grep '^\(PASS\|FAIL\) 2a' "$W/n6c.out" | cut -c1-120 | tr '\n' '|')"
r8_fails() { [ "$RC6" -ne 0 ] && grep -q '^FAIL 2a (r8) the attacker did not run' "$W/n6c.out" && ! grep -q '^PASS 2a (r8) the rewritten tail did not run' "$W/n6c.out"; }
row N6-ROW-2A-NOT-VACUOUS red-on-r16 "row 2a FAILS (does not pass) when the attacker never ran" r8_fails
fi

echo "== $V: $pass PASS $fail FAIL"
[ "$fail" -eq 0 ]
