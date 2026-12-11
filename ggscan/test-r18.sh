#!/bin/bash
# test-r18.sh -- round 18 rows: a pushed file ggshield skipped for size is refused; the only way through is a reviewed exception line
# `<path> <sha256>` in a root-owned file beside the hook folder (security's ruling of 24/25 Nov 2026, bead runcove-0cn27.124).
#   bash test-r18.sh r18 [WORKDIR]       this tree: every row PASS
#   bash test-r18.sh r17snap [WORKDIR]   the round-17 snapshot (~/.local/share/ggshield-hooks-src.r17): rows tagged [red-on-r17] MUST FAIL,
#                                        rows tagged [green-both] pass on both
#   bash test-r18.sh mutA..mutP [WORKDIR]  this tree with ONE check taken out: that check's rows MUST FAIL (r19 added mutG..mutN and section Q;
#                                        r21 added mutO and mutP and section R)
# ONLY="B" etc. runs sections. No sudo, no install; WORKDIR must not exist or be empty; nothing is deleted.
# It runs the hook folder's ggshield-prepush-scan (a COPY of the tree's files/ named ggshield-git-hooks, so the exception file
# ggshield-git-hooks.exceptions can sit beside it in WORKDIR) with a stub ggshield that skips any commit file whose patch is over 1 MiB (the stub's own limit; the real one is set by the GitGuardian server)
# ("Skipped commit://<sha>/<path>: content is over 1,048,576 bytes", exit 0, as ggshield 1.57.0 does) and finds FAKESECRET otherwise.
# In this test layout everything is owned by the test user, and the exception file must be owned by the owner of the hook folder
# (root when installed), so "owned by someone else" is tested on the function itself (row B-OWNER), not through a push.
V=${1:?r18, r17snap or mutA..mutP}
SRC=$(cd "$(dirname "$0")" && pwd -P)
W=${2:-/private/tmp/qd-scratch/prepush-r18/run/t-$V}
[ "$(id -u)" -ne 0 ] || { echo "run as the user, not root" >&2; exit 2; }
mkdir -p "$W" && [ -z "$(ls -A "$W")" ] || { echo "WORKDIR $W must be empty" >&2; exit 2; }
case $V in
r18) TREE=$SRC ;;
r17snap) TREE=$(cd "$SRC/../ggshield-hooks-src.r17" && pwd -P) ;;
mutA | mutB | mutC | mutD | mutE | mutF | mutG | mutH | mutI | mutJ | mutK | mutL | mutM | mutN | mutO | mutP)
    TREE=$W/mut-tree; mkdir "$TREE" && cp -Rp "$SRC/files" "$TREE/" || exit 2
    python3 -I - "$V" "$TREE/files/ggshield-oversize.py" <<'PYEOF' || { echo "mutant $V not applied" >&2; exit 2; }
import sys
v, p = sys.argv[1:3]
s = open(p).read()
def sub(old, new):
    global s
    assert s.count(old) == 1, old
    s = s.replace(old, new)
if v == "mutA":      # path only: the hash is not compared
    sub("if (path, digest) in allowed:", "if any(a[0] == path for a in allowed):")
elif v == "mutB":    # a symbolic link is followed
    sub("    if stat.S_ISLNK(st.st_mode):\n", "    if False:\n")
elif v == "mutC":    # group- and world-writable are accepted
    sub("    if st.st_mode & 0o022:\n", "    if False:\n")
elif v == "mutD":    # the owner is not checked
    sub("    if st.st_uid != want_uid:\n", "    if False:\n")
elif v == "mutE":    # a malformed line is skipped, not refused
    sub('            refuse("line " + str(n) + " of " + clean(path) + " is not', '            continue\n            refuse("line " + str(n) + " of " + clean(path) + " is not')
elif v == "mutF":    # a spelling is normalised before the comparison
    sub("allowed.add((p, h))", "allowed.add((__import__('os').path.normpath(p), h))")
elif v == "mutG":    # Q1: the helper tolerates an error / failed-scan line in the judge's report next to the skip
    sub("        elif not any(p.match(ln) for p in JUDGE_OK_LINES):\n            refuse(\"the scan was incomplete for more than a skipped file\")",
        "        elif not any(p.match(ln) for p in JUDGE_OK_LINES) and \"error line(s)\" not in ln and \"failed or its results\" not in ln:\n            refuse(\"the scan was incomplete for more than a skipped file\")")
elif v == "mutH":    # Q2: the helper tolerates the judge's "commit missing from the JSON" report next to the skip
    sub("        elif not any(p.match(ln) for p in JUDGE_OK_LINES):\n            refuse(\"the scan was incomplete for more than a skipped file\")",
        "        elif not any(p.match(ln) for p in JUDGE_OK_LINES) and \"are not the range's\" not in ln:\n            refuse(\"the scan was incomplete for more than a skipped file\")")
elif v == "mutI":    # count mismatch: the number of skipped files the second run lists is not compared with the judge's
    sub("    if skipped != n:\n", "    if False:\n")
elif v == "mutJ":    # non-size skip: a skip for another reason is ignored, not refused
    sub("        if not m:\n            refuse(\"a file was skipped for a reason other than size\")", "        if not m:\n            continue")
elif v == "mutK":    # wrong version: no version check
    sub("    out = ANSI.sub(", "    return\n    out = ANSI.sub(")
elif v == "mutL":    # P2a/P2b: the working-tree file is hashed, not the committed blob
    sub('    spec = sha + ":" + path\n', '    spec = sha + ":" + path\n    if os.path.exists(path):\n        return open(path, "rb").read()\n')
elif v == "mutM":    # P1: a file absent at the pushed tip counts as deleted, though an earlier commit of the push added it
    sub('    spec = sha + ":" + path\n', '    spec = sha + ":" + path\n    if git("cat-file", "-e", "HEAD:" + path, check=False).returncode != 0:\n        return None\n')
elif v == "mutN":    # a path with a space is not a valid exception line
    sub('LINE = re.compile(r"^([^\\s\\x00-\\x1f\\x7f](?:[^\\x00-\\x1f\\x7f]*[^\\s\\x00-\\x1f\\x7f])?) ([0-9a-f]{64})$")', 'LINE = re.compile(r"^(\\S+) ([0-9a-f]{64})$")')
elif v == "mutO":    # R-DROPPED-CLEAN, R-RESULTS-NO-SKIP, R-RESULTS-TWICE: the judge's "file results" lines are not compared with the skipped files
    sub("    check_judge_results(results, docs)\n", "")
elif v == "mutP":    # R-FOUR-SKIPS: more than three files skipped in one commit are not refused
    sub("    check_few_per_commit(docs)\n", "")
open(p, "w").write(s)
PYEOF
    ;;
*) echo "r18, r17snap or mutA..mutP" >&2; exit 2 ;;
esac
pass=0; fail=0
ok() { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
ONLY=${ONLY:-}
want() { [ -z "$ONLY" ] || case " $ONLY " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }
GITPATH=/opt/homebrew/bin:/usr/bin:/bin
g() { env -i PATH=$GITPATH HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 git "$@"; }
BREW=/opt/homebrew/etc/gitconfig; BREWSHA=$(shasum -a 256 < "$BREW" | cut -d" " -f1)   # round 3: taken at the start (it was a pinned sha that went stale when the live file changed); the guard asks that the suite did not touch it
guard() { [ "$(shasum -a 256 < "$BREW" | cut -d' ' -f1)" = "$BREWSHA" ]; }
guard && ok "GUARD-pre ($V) real $BREW sha unchanged" || { bad "GUARD-pre ($V) real $BREW sha CHANGED"; exit 1; }
row() { local r=$1 t=$2 d=$3; shift 3; if "$@"; then ok "$r [$t] ($V) $d"; else bad "$r [$t] ($V) $d"; fi; }

# ---- the stub ggshield: skips a file whose patch is over 1 MiB, finds FAKESECRET in the others
STUB=$W/stub; mkdir -p "$STUB" "$W/logs"
cat > "$STUB/ggshield" <<'PYEOF'
#!/usr/bin/env python3
import sys, os, re, json, subprocess
a = sys.argv[1:]
if a[:1] == ["--version"]:
    print("ggshield, version " + os.environ.get("STUBVER", "1.57.0")); sys.exit(0)
calls = os.path.join(os.path.dirname(os.path.abspath(__file__)), "calls")   # r19: which call of this scan is this (1 = the judge's, 2 = the oversize helper's)
ncall = 1 + (int(open(calls).read()) if os.path.exists(calls) else 0); open(calls, "w").write(str(ncall))
rng = a[-1].split()
commits = subprocess.run(["git", "rev-list", *rng, "--"], capture_output=True, text=True, check=True).stdout.split()
scans, tot = [], 0
for c in commits:
    out = subprocess.run(["git", "show", c, "--raw", "-z", "--patch"], capture_output=True).stdout
    n = 0; ents = []   # r20: one entry per document sent (not the skipped ones), clean files too (main's judge compares them by name)
    for ch in re.split(rb"(?:^|\n|\0)diff --git ", out)[1:]:
        m = re.search(rb"(?m)^\+\+\+ b/(.*)$", ch) or re.search(rb"(?m)^--- a/(.*)$", ch)   # a deleted file has only the a/ header
        if len(ch) > 1048576:
            pth = m.group(1).rstrip(b"\t").decode() if m else "?"   # git ends the "+++ b/<path>" line of a path with a space with a TAB; ggshield ignores it
            why = "its encoding cannot be detected" if os.environ.get("STUBREASON") else "content is over 1,048,576 bytes"
            for _ in range(2 if os.environ.get("STUBEXTRA") and ncall >= 2 else 1):
                sys.stderr.write("Skipped commit://%s/%s: %s\n" % (c, pth, why))
            continue
        hit = bool(m and any(b"FAKESECRET" in l for l in ch[m.end():].split(b"\n") if l.startswith(b"+")))
        if m and os.environ.get("STUBDROPENT") == m.group(1).rstrip(b"\t").decode(): continue   # r21: ggshield answers for every document but this one (clean) file
        if m: ents.append({"filename": m.group(1).rstrip(b"\t").decode(), "total_incidents": int(hit), "incidents": [{"type": "Fake"}] if hit else []})
        if hit: n = 1
    tot += n
    scans.append({"type": "commit", "id": c, "total_incidents": n,
                  "entities_with_incidents": ents})
if os.environ.get("STUBERR"): sys.stderr.write("Error: Scanning failed. Results may be incomplete.\n")
if os.environ.get("STUBDROP") and scans: scans.pop()
print(json.dumps({"type": "commit-range", "total_incidents": tot, "scans": scans}))
sys.exit(1 if tot else 0)
PYEOF
chmod 755 "$STUB/ggshield"

# ---- the hook folder (a copy of the tree's files/, named ggshield-git-hooks) and the exception file beside it
HD=$W/h/ggshield-git-hooks; HX=$HD.exceptions
mkdir -p "$W/h" && . "$SRC/render-test-scan.sh" && render_hooks_copy "$TREE/files" "$HD" "$STUB:/usr/local/bin:/usr/bin" || exit 2   # round 3: a TEST COPY whose scan names the stub; the installed scan has no override

# ---- fixtures: D (repo), URL (remote), LOC (pushed tip), REM (remote tip before)
newrepo() { D=$W/$1; URL=$W/$1.git; g init -q --bare "$URL" && g init -q -b main "$D" && g -C "$D" config user.email t@t && g -C "$D" config user.name t \
    && g -C "$D" config commit.gpgsign false && g -C "$D" remote add origin "$URL"; }
commit() { g -C "$D" add -A && g -C "$D" commit -q -m "$1"; }
bigfile() { python3 -I -c 'import sys; open(sys.argv[1], "w").write("".join("line %d %s\n" % (i, "x" * 40) for i in range(23000)))' "$1"; }   # about 1.2 MiB
fx_big() { # NAME [PATH]: B (small, pushed), then PATH (default big.dat) added at over 1 MiB
    newrepo "$1"; echo base > "$D/b.txt"; commit B; REM=$(g -C "$D" rev-parse HEAD); g -C "$D" push -q origin main
    BIGPATH=${2:-big.dat}; mkdir -p "$(dirname "$D/$BIGPATH")"; bigfile "$D/$BIGPATH"; commit BIG; LOC=$(g -C "$D" rev-parse HEAD)
    BIGSHA=$(shasum -a 256 < "$D/$BIGPATH" | cut -d' ' -f1); }
scan() { # ROW: the real scan, in a copy of the hook folder, run in $D with the pushed ref line on stdin; sets RC
    local row; row=$(printf %s "$1" | tr -c 'A-Za-z0-9._-' _); shift
    rm -f "$STUB/calls"
    ( cd "$D" && printf 'refs/heads/main %s refs/heads/main %s\n' "$LOC" "$REM" | env -i PATH="$STUB:$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null \
        GIT_TERMINAL_PROMPT=0 TMPDIR="$W/tmp" "$@" sh "$HD/ggshield-prepush-scan" origin "$URL" ) > "$W/logs/$row.out" 2>&1 </dev/null
    RC=$?; }
mkdir -p "$W/tmp"
exc() { rm -f "$HX"; printf "$@" > "$HX"; chmod 644 "$HX"; }          # exc 'format' args...: a fresh exception file, 0644, owned by the test user
noexc() { rm -f "$HX"; }
passed() { [ "$RC" -eq 0 ]; }
refused() { [ "$RC" -ne 0 ]; }
said() { grep -q -- "$2" "$W/logs/$(printf %s "$1" | tr -c 'A-Za-z0-9._-' _).out"; }                          # ROW TEXT
refused_for() { refused && said "$1" "$2"; }                          # ROW TEXT: refused, and the output holds TEXT
passed_for() { passed && said "$1" "$2"; }

# ================= B: refusal, exception, and what does not match
if want B; then
fx_big b1
noexc; scan B1
row B-REFUSED red-on-r17 "a file ggshield skipped for size (big.dat, 1.2 MiB), no exception file: refused, and the message names big.dat and says no reviewed exception" refused_for B1 "big.dat.*no reviewed exception"
row B-NO-PIECES red-on-r17 "the pieces re-scan is gone: no files/ggshield-pieces.py, and the scan does not mention it" bash -c '[ ! -e "$1/files/ggshield-pieces.py" ] && ! grep -q "ggshield-pieces" "$1/files/ggshield-prepush-scan"' _ "$TREE"
exc '%s %s\n' big.dat "$BIGSHA"; scan B2
row B-MATCH red-on-r17 "exception line 'big.dat <sha256>' matching path and content: passes, and says it went through on the reviewed exception" passed_for B2 "reviewed exception"
exc '%s %s\n' big.dat "$(printf x | shasum -a 256 | cut -d' ' -f1)"; scan B3
row B-DIFFSHA red-on-r17 "the SAME path with a DIFFERENT sha-256: refused" refused_for B3 "big.dat.*no reviewed exception"
exc '%s %s\n' other.dat "$BIGSHA"; scan B3b
row B-OTHERPATH red-on-r17 "the right sha-256 under another path: refused" refused_for B3b "big.dat.*no reviewed exception"
# spellings of the path: none is the repo-relative path git holds, so none matches
for sp in './big.dat' 'x/../big.dat' '/big.dat' 'big.dat/' ; do
    exc '%s %s\n' "$sp" "$BIGSHA"; scan "B4-$sp"
    row "B-SPELLING[$sp]" red-on-r17 "exception written as '$sp' (not the repo-relative spelling big.dat): does not match, refused" refused_for "B4-$sp" "big.dat.*no reviewed exception"
done
fx_big b5 sub/dir/big.dat
exc '%s %s\n' 'sub/dir/../dir/big.dat' "$BIGSHA"; scan B5
row B-SPELLING-DIR red-on-r17 "sub/dir/big.dat with an exception spelled sub/dir/../dir/big.dat: refused" refused_for B5 "sub/dir/big.dat.*no reviewed exception"
exc '%s %s\n' 'sub/dir/big.dat' "$BIGSHA"; scan B5b
row B-MATCH-DIR red-on-r17 "the same file with the exact path sub/dir/big.dat: passes on the exception" passed_for B5b "reviewed exception"
exc 'a/b %s\nsub/dir/big.dat %s\n' "$(printf y | shasum -a 256 | cut -d' ' -f1)" "$BIGSHA"; scan B5c
row B-MATCH-SECOND red-on-r17 "the matching line is the second of two: passes" passed_for B5c "reviewed exception"
fi

# ================= F: the exception file itself
if want F; then
fx_big f1
# a symbolic link to a good file
exc '%s %s\n' big.dat "$BIGSHA"; mv "$HX" "$W/real.exceptions"; ln -s "$W/real.exceptions" "$HX"; scan F1; rm -f "$HX"
row F-SYMLINK red-on-r17 "the exception file is a symbolic link to a file that would match: refused with a message naming the link" refused_for F1 "symbolic link"
# dangling link
ln -s "$W/nowhere" "$HX"; scan F1b; rm -f "$HX"
row F-SYMLINK-DANGLING red-on-r17 "the exception file is a dangling symbolic link: refused (not read as 'no exceptions')" refused_for F1b "symbolic link"
# group- and world-writable
exc '%s %s\n' big.dat "$BIGSHA"; chmod 664 "$HX"; scan F2
row F-GROUPW red-on-r17 "exception file mode 0664 (group-writable): refused" refused_for F2 "writable"
exc '%s %s\n' big.dat "$BIGSHA"; chmod 646 "$HX"; scan F2b
row F-WORLDW red-on-r17 "exception file mode 0646 (world-writable): refused" refused_for F2b "writable"
exc '%s %s\n' big.dat "$BIGSHA"; chmod 600 "$HX"; scan F2c
row F-MODE600 red-on-r17 "control: mode 0600 (not writable by others) passes" passed_for F2c "reviewed exception"
# a directory
rm -f "$HX"; mkdir "$HX"; scan F3; rmdir "$HX"
row F-NOTFILE red-on-r17 "the exception 'file' is a directory: refused" refused_for F3 "not a regular file"
# owner, on the function itself: owned by uid+1 (root-owned is the real case; a push cannot make a file owned by someone else without root)
cat > "$W/owner-probe.py" <<'PYEOF'
import importlib.util, os, sys
spec = importlib.util.spec_from_file_location("oversize", sys.argv[1] + "/files/ggshield-oversize.py")
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
f = sys.argv[2]
try:
    m.read_exceptions(f, os.getuid())
except SystemExit:
    print("BAD-REFUSED-OWN"); sys.exit(1)
try:
    m.read_exceptions(f, os.getuid() + 1)
except SystemExit as e:
    print("REFUSED-OTHER-OWNER", e.code); sys.exit(0)
print("BAD-ACCEPTED-OTHER-OWNER"); sys.exit(1)
PYEOF
exc '%s %s\n' big.dat "$BIGSHA"
owner_ok() { python3 -I -B "$W/owner-probe.py" "$TREE" "$HX" > "$W/logs/owner.out" 2>&1 && grep -q '^REFUSED-OTHER-OWNER 1' "$W/logs/owner.out" && grep -q 'not owned by' "$W/logs/owner.out"; }
row B-OWNER red-on-r17 "read_exceptions on a file owned by the caller: accepted when the expected owner is the caller, refused ('not owned by') when it is another uid" owner_ok
fi

# ================= M: malformed lines refuse the push
if want M; then
fx_big m1
mal() { # NAME 'file content (printf format)' args
    local n=$1; shift; exc "$@"; scan "M-$n"
    row "M-$n" red-on-r17 "malformed exception file ($n): refused, message names the line and the format" refused_for "M-$n" "line [0-9]* of .* is not"; }
mal NO-SHA 'big.dat\n'
mal SHORT-SHA 'big.dat %s\n' "${BIGSHA%????}"
mal UPPER-SHA 'big.dat %s\n' "$(printf %s "$BIGSHA" | tr a-f A-F)"
mal TAB 'big.dat\t%s\n' "$BIGSHA"
mal BLANK-LINE '\n'
mal BLANK-BETWEEN 'big.dat %s\n\nx %s\n' "$BIGSHA" "$BIGSHA"
mal CRLF 'big.dat %s\r\n' "$BIGSHA"
mal PATH-EMPTY ' %s\n' "$BIGSHA"
mal EXTRA-FIELD 'big.dat %s extra\n' "$BIGSHA"
exc 'big\377.dat %s\n' "$BIGSHA"; scan M-NOT-UTF8
row M-NOT-UTF8 red-on-r17 "malformed exception file (not UTF-8): refused, message says so" refused_for M-NOT-UTF8 "not UTF-8 text"
# a good line first does not excuse a bad second one
mal GOOD-THEN-BAD 'big.dat %s\nbroken\n' "$BIGSHA"
# the line number is the right one
exc 'big.dat %s\nbroken\n' "$BIGSHA"; scan M-LINENO
row M-LINENO red-on-r17 "the message names line 2" refused_for M-LINENO "line 2 of"
# an empty file holds no exception (and is not malformed): the file is refused for size
exc ''; scan M-EMPTY
row M-EMPTY red-on-r17 "an empty exception file: no exceptions, so the oversize file is refused as such" refused_for M-EMPTY "big.dat.*no reviewed exception"
# a malformed file is read only when a file was skipped for size: a push of small files does not touch it
fx_basic() { newrepo "$1"; echo base > "$D/b.txt"; commit B; REM=$(g -C "$D" rev-parse HEAD); g -C "$D" push -q origin main; echo small > "$D/c.txt"; commit C; LOC=$(g -C "$D" rev-parse HEAD); }
fx_basic m2; exc 'broken\n'; scan M-SMALL
row M-SMALL green-both "a malformed exception file does not matter to a push with no size-skipped file: passes" passed
fi

# ================= C: controls
if want C; then
fx_big c1; exc '%s %s\n' big.dat "$BIGSHA"
# a secret in another file of the same push is still found whatever the exception says
echo FAKESECRET > "$D/s.txt"; commit SEC; LOC=$(g -C "$D" rev-parse HEAD); scan C1
row C-SECRET green-both "an exception for big.dat does not excuse a secret in another file of the push: refused" refused
noexc
newrepo c2; echo base > "$D/b.txt"; commit B; REM=$(g -C "$D" rev-parse HEAD); g -C "$D" push -q origin main; echo small > "$D/c.txt"; commit C; LOC=$(g -C "$D" rev-parse HEAD); scan C2
row C-CLEAN green-both "a clean small push with no exception file at all: passes" passed
newrepo c3; echo base > "$D/b.txt"; commit B; REM=$(g -C "$D" rev-parse HEAD); g -C "$D" push -q origin main; echo FAKESECRET > "$D/s.txt"; commit S; LOC=$(g -C "$D" rev-parse HEAD); scan C3
row C-SECRET-ALONE green-both "a secret alone: refused" refused
# a commit that DELETES the big file adds nothing to scan (as r17)
fx_big c4; g -C "$D" push -q origin main; REM=$LOC; g -C "$D" rm -q big.dat; commit DEL; LOC=$(g -C "$D" rev-parse HEAD); noexc
C4VER=; [ "$V" != r17snap ] || C4VER=STUBVER=1.56.1   # r21: the r17 tree pins ggshield 1.56.1, so its stub must say that (else the row fails as a fixture artefact)
scan C4 $C4VER
row C-DELETE green-both "a commit that deletes the big file: nothing to scan, passes (same as r17)" passed
fi

# ================= Q (round 19): the findings 5, 6 and 7 of the r18 review; each row has its own mutant (mutG..mutN), red on it
if want Q && [ "$V" != r17snap ]; then
fx_big q1; exc '%s %s\n' big.dat "$BIGSHA"
scan Q0
row Q0-CONTROL green-both "control: exception matches, nothing else wrong: passes on the reviewed exception" passed_for Q0 "reviewed exception"
scan Q1 STUBERR=1
row Q1-SKIP-PLUS-ERROR r19 "a skip PLUS an 'Error: Scanning failed' line, with a matching exception: refused (mutG)" refused_for Q1 "more than a skipped file"
scan Q2 STUBDROP=1
row Q2-SKIP-PLUS-MISSING-COMMIT r19 "a skip PLUS a commit missing from ggshield's JSON, with a matching exception: refused (mutH)" refused_for Q2 "more than a skipped file"
scan Q3 STUBEXTRA=1
row Q3-COUNT-MISMATCH r19 "the second scan lists more skipped files than the judge counted: refused (mutI)" refused_for Q3 "not the 1 the scan counted"
scan Q4 STUBREASON=1
row Q4-NON-SIZE-SKIP r19 "a file skipped for a reason other than size (encoding), with an exception for its path: refused (mutJ)" refused_for Q4 "reason other than size"
scan Q5 STUBVER=1.56.1
row Q5-WRONG-VERSION r19 "ggshield reports 1.56.1, not the pinned 1.57.0, with a matching exception: refused (mutK)" refused_for Q5 "not version 1.57.0"
# the working tree differs from the commit: the committed blob decides
fx_big q6; echo extra >> "$D/big.dat"; WT=$(shasum -a 256 < "$D/big.dat" | cut -d' ' -f1)
exc '%s %s\n' big.dat "$WT"; scan Q6a
row Q6a-WORKTREE-SHA r19 "the exception holds the WORKING-TREE sha, the commit holds other content: refused (mutL)" refused_for Q6a "big.dat.*no reviewed exception"
exc '%s %s\n' big.dat "$BIGSHA"; scan Q6b
row Q6b-COMMIT-SHA r19 "the exception holds the COMMITTED sha while the working tree differs: passes (mutL)" passed_for Q6b "reviewed exception"
# P1: added and deleted in the one push
fx_big q7; g -C "$D" rm -q big.dat; commit DEL; LOC=$(g -C "$D" rev-parse HEAD); noexc; scan Q7
row Q7-ADD-THEN-DELETE r19 "a big file added by one commit and deleted by the next, in ONE push, no exception: refused (mutM)" refused_for Q7 "big.dat.*no reviewed exception"
# finding 7: a path with a space (git ends its patch header line with a TAB, which ggshield ignores)
fx_big q8 "my big.dat"; exc '%s %s\n' "my big.dat" "$BIGSHA"; scan Q8
row Q8-SPACE-PATH r19 "a path with a space, exact exception line: passes on the exception (mutN)" passed_for Q8 "reviewed exception"
fx_big q9 "sub dir/big file.dat"; exc '%s %s\n' "sub dir/big file.dat" "$BIGSHA"; scan Q9
row Q9-SPACES-DIR r19 "spaces in the directory and the file name: passes on the exception (mutN)" passed_for Q9 "reviewed exception"
fi

# ================= R (round 21): the r20 review's findings 1 and 3. Rows R1-R3 need mutO, R4 needs mutP; each is red only on its own mutant.
# main's judge compares each commit's file results with the documents ggshield sends; the helper (check_judge_results) accepts the "N sent without a
# result" line only when it is exactly what the skipped files explain. A reply that also leaves a clean file unanswered would otherwise ride on the exception.
if want R && [ "$V" != r17snap ]; then
fx_big_clean() { # NAME: B pushed, then ONE commit that adds big.dat (1.2 MiB) and clean.txt (small)
    newrepo "$1"; echo base > "$D/b.txt"; commit B; REM=$(g -C "$D" rev-parse HEAD); g -C "$D" push -q origin main
    bigfile "$D/big.dat"; echo fine > "$D/clean.txt"; commit BIGCLEAN; LOC=$(g -C "$D" rev-parse HEAD)
    BIGSHA=$(shasum -a 256 < "$D/big.dat" | cut -d' ' -f1); }
MISMATCH="file result mismatch the skipped files do not explain"
# (a) a clean file's entry dropped in the commit that also holds the skipped file
fx_big_clean r1; exc '%s %s\n' big.dat "$BIGSHA"
scan R0
row R0-CONTROL r21 "control: big.dat and clean.txt in one commit, exception for big.dat, ggshield answers for clean.txt: passes on the exception" passed_for R0 "reviewed exception"
scan R1 STUBDROPENT=clean.txt
row R1-DROPPED-CLEAN r21 "ggshield leaves clean.txt without a result in the commit that holds the skipped big.dat, exception for big.dat: refused (mutO)" refused_for R1 "$MISMATCH"
# (b) a results line for a commit that has no skipped file
newrepo r2; echo base > "$D/b.txt"; commit B; REM=$(g -C "$D" rev-parse HEAD); g -C "$D" push -q origin main
bigfile "$D/big.dat"; commit BIG; echo fine > "$D/clean2.txt"; commit CLEAN2; LOC=$(g -C "$D" rev-parse HEAD)
BIGSHA=$(shasum -a 256 < "$D/big.dat" | cut -d' ' -f1); exc '%s %s\n' big.dat "$BIGSHA"
scan R2a
row R2a-CONTROL r21 "control: two commits (big.dat, then clean2.txt), exception for big.dat: passes on the exception" passed_for R2a "reviewed exception"
scan R2 STUBDROPENT=clean2.txt
row R2-RESULTS-NO-SKIP r21 "ggshield leaves clean2.txt unanswered in a second commit that skipped nothing, exception for big.dat: refused (mutO)" refused_for R2 "$MISMATCH"
# (c) a second results line for the same commit: the real judge cannot print one (a commit listed twice adds a line the helper refuses first), so the helper is
# fed the judge's own report from R3 (a real one), once as it is and once with its results line doubled
fx_big_clean r3; exc '%s %s\n' big.dat "$BIGSHA"; scan R3
grep -E '^ggshield: (ggshield skipped|the scan of commit|error kinds reported|the [0-9]+ commit\(s\) of)' "$W/logs/R3.out" > "$W/judge-ok.err"
grep '^ggshield: the scan of commit' "$W/judge-ok.err" > "$W/judge-line.err"
{ sed -n '1p' "$W/judge-ok.err"; cat "$W/judge-line.err" "$W/judge-line.err"; sed -n '3,$p' "$W/judge-ok.err"; } > "$W/judge-twice.err"
feed() { # ROW ERRFILE: the helper itself on a judge report file, in $D, same range the hook gave the judge
    local row=$1; rm -f "$STUB/calls"
    ( cd "$D" && env -i PATH="$STUB:$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 TMPDIR="$W/tmp" \
        python3 -I "$HD/ggshield-oversize.py" "$2" "$LOC ^$REM" ) > "$W/logs/$row.out" 2>&1 </dev/null; RC=$?; }
row R3a-FEED-SHAPE r21 "the judge report taken from R3 has one skip line, one results line and the two closing lines (so the feed below is a real report)" \
    bash -c '[ "$(wc -l < "$1")" -eq 4 ] && [ "$(wc -l < "$2")" -eq 1 ]' _ "$W/judge-ok.err" "$W/judge-line.err"
feed R3b "$W/judge-ok.err"
row R3b-CONTROL r21 "control: the helper on that real report, exception for big.dat: passes on the exception" passed_for R3b "reviewed exception"
feed R3 "$W/judge-twice.err"
row R3-RESULTS-TWICE r21 "the same report with its results line printed twice for the one commit: refused (mutO)" refused_for R3 "$MISMATCH"
# (finding 3) more than three files skipped for size in one commit: the judge names three, so the fourth is not shown to be a skipped file
newrepo r4; echo base > "$D/b.txt"; commit B; REM=$(g -C "$D" rev-parse HEAD); g -C "$D" push -q origin main
for f in a3 b3 c3; do bigfile "$D/$f.dat"; done; commit THREE; LOC=$(g -C "$D" rev-parse HEAD)
BIGSHA=$(shasum -a 256 < "$D/a3.dat" | cut -d' ' -f1); exc 'a3.dat %s\nb3.dat %s\nc3.dat %s\n' "$BIGSHA" "$BIGSHA" "$BIGSHA"; scan R4a
row R4a-THREE-SKIPS r21 "control: three files skipped for size in one commit, an exception line for each: passes" passed_for R4a "reviewed exception"
newrepo r5; echo base > "$D/b.txt"; commit B; REM=$(g -C "$D" rev-parse HEAD); g -C "$D" push -q origin main
for f in a4 b4 c4 d4; do bigfile "$D/$f.dat"; done; commit FOUR; LOC=$(g -C "$D" rev-parse HEAD)
exc 'a4.dat %s\nb4.dat %s\nc4.dat %s\nd4.dat %s\n' "$BIGSHA" "$BIGSHA" "$BIGSHA" "$BIGSHA"; scan R4
row R4-FOUR-SKIPS r21 "four files skipped for size in one commit, an exception line for each: refused, message says 4 files (mutP)" refused_for R4 "has 4 files skipped for size"
fi

guard && ok "GUARD-post ($V) real $BREW sha unchanged" || bad "GUARD-post ($V) real $BREW sha CHANGED"
echo "== $V: $pass PASS $fail FAIL"
[ "$fail" -eq 0 ]
