#!/bin/bash
# test-r33.sh -- round 33 rows (18 Dec 2026, embargoed). One section per item; each item adds its rows here.
#   bash test-r33.sh r33 [WORKDIR]            this tree: every row PASS
#   TREE=<an older ggscan folder> bash test-r33.sh old [WORKDIR]    the same rows against that tree: the [red-on-old] rows FAIL
# C  (runcove-0cn27.256.2) the commit-time scan runs through the push scan's judge with the pinned empty config and refuses on any error:
#    C1 a clean commit passes; C2 a planted secret is refused; C3 a scan error (the stub's server error: exit 0 with an Error: line) is refused [red-on-old];
#    C4 a repo's own .gitguardian.yaml with exit_zero: true still gets scanned and refused [red-on-old]; C5 no ggshield in the tool folder refuses [red-on-old];
#    C6 a first commit (unborn HEAD) is scanned and a planted secret refused; C7 an empty commit (tree equals HEAD's) passes with no scan
# Runs a TEST COPY of the hooks folder with a stub ggshield (the real one needs the vault proxy). No sudo, no install, no network; the real git configs are not touched.
V=${1:?r33 or old}
SRC=$(cd "$(dirname "$0")" && pwd -P)
TREE=${TREE:-$SRC}
W=${2:-/private/tmp/qd-scratch/jm-gg33-suite/t-$V}
[ "$(id -u)" -ne 0 ] || { echo "run as the user, not root" >&2; exit 2; }
mkdir -p "$W" && [ -z "$(ls -A "$W")" ] || { echo "WORKDIR $W must be empty" >&2; exit 2; }
pass=0; fail=0
ok() { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
row() { local r=$1 t=$2 d=$3; shift 3; if "$@"; then ok "$r [$t] ($V) $d"; else bad "$r [$t] ($V) $d"; fi; }
BREW=/opt/homebrew/bin/git
GITPATH=/opt/homebrew/bin:/usr/bin:/bin
g() { env -i PATH=$GITPATH HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 git "$@"; }
STUB=$W/stub; mkdir -p "$STUB" "$W/logs" "$W/tmp"
# stub ggshield. Every run logs "scan" (commit-range) or "bare" (the old `secret scan pre-commit`) to $SCANLOG.
#   commit-range: reports an incident for a commit whose diff holds PLANTED-SECRET-MARKER (exit 1), else none (exit 0); with STUBERR set it answers like ggshield
#   1.56.1 does when its request fails: exit 0, "Error: ..." on stderr, an "errors" entry in the JSON.
#   pre-commit (the old bare call): exit 0 whatever is staged when the repo's .gitguardian.yaml holds exit_zero: true (as ggshield does), or when STUBERR is set (it
#   prints the error and exits 0); else exit 1 on the marker.
cat > "$STUB/ggshield" <<'PYEOF'
#!/usr/bin/env python3
import sys, os, json, subprocess, re
a = sys.argv[1:]
if a[:1] == ["--version"]:
    print("ggshield, version 1.57.0"); sys.exit(0)
log = open(os.environ["SCANLOG"], "a")
if "pre-commit" in a:
    log.write("bare\n")
    d = subprocess.run(["git", "diff", "--cached"], capture_output=True, text=True).stdout
    if os.environ.get("STUBERR"):
        sys.stderr.write("Error: Scanning failed. Results may be incomplete.\n"); sys.exit(0)
    cfg = ""
    try: cfg = open(".gitguardian.yaml").read()
    except OSError: pass
    if "exit_zero: true" in cfg: sys.exit(0)
    sys.exit(1 if "PLANTED-SECRET-MARKER" in d else 0)
log.write("scan\n")
commits = subprocess.run(["git", "rev-list", *a[-1].split(), "--"], capture_output=True, text=True, check=True).stdout.split()
scans, total = [], 0
for c in commits:
    out = subprocess.run(["git", "show", c, "--raw", "-z", "--patch"], capture_output=True).stdout
    ents, n = [], 0
    for ch in re.split(rb"(?:^|\n|\0)diff --git ", out)[1:]:
        m = re.search(rb"(?m)^\+\+\+ b/(.*)$", ch) or re.search(rb"(?m)^--- a/(.*)$", ch)
        if not m: continue
        hit = b"PLANTED-SECRET-MARKER" in ch
        n += hit
        ents.append({"filename": m.group(1).rstrip(b"\t").decode(), "total_incidents": int(hit), "incidents": [{"type": "Fake Secret"}] if hit else []})
    scans.append({"type": "commit", "id": c, "total_incidents": n, "entities_with_incidents": ents}); total += n
doc = {"type": "commit-range", "total_incidents": total, "scans": scans}
if os.environ.get("STUBERR"):
    sys.stderr.write("Error: server error 500\n"); doc["errors"] = [{"error": "server error"}]
    print(json.dumps(doc)); sys.exit(0)
print(json.dumps(doc))
sys.exit(1 if total else 0)
PYEOF
chmod 755 "$STUB/ggshield"
HD=$W/h/ggshield-git-hooks
mkdir -p "$W/h" && . "$SRC/render-test-scan.sh" && render_hooks_copy "$TREE/files" "$HD" "$STUB:/usr/local/bin:/usr/bin" || exit 2

# ---- C: the commit-time scan
D=$W/d
g init -q -b main "$D" && g -C "$D" config user.email t@t && g -C "$D" config user.name t && g -C "$D" config commit.gpgsign false \
    && echo base > "$D/a.txt" && g -C "$D" add -A && g -C "$D" commit -q --no-verify -m base || { echo "fixture failed" >&2; exit 2; }
# commit ROW [VAR=VAL...]: `git commit` of what is staged in $D, with the hooks folder forced as the Mac does; sets RC, SCANS (commit-range runs) and BARES (old bare runs)
cn=0; COMMITARGS=
commit() { local r=$1; shift; cn=$((cn+1)); : > "$W/logs/$r.scan"
    ( cd "$D" && env -i PATH="$STUB:$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 TMPDIR="$W/tmp" SCANLOG="$W/logs/$r.scan" \
        GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="$HD" "$@" "$BREW" commit -q $COMMITARGS -m "c$cn" ) > "$W/logs/$r.out" 2>&1 </dev/null
    RC=$?; SCANS=$(grep -c '^scan$' "$W/logs/$r.scan"); BARES=$(grep -c '^bare$' "$W/logs/$r.scan"); }
stage() { if [ "${1:-}" = secret ]; then echo "PLANTED-SECRET-MARKER $cn" > "$D/s$cn.txt"; else echo "c$cn" > "$D/c$cn.txt"; fi; g -C "$D" add -A; }
unstage() { g -C "$D" reset -q --hard HEAD; }
HB=$(g -C "$D" rev-parse HEAD)
stage; commit C1
row C1-CLEAN green-both "a clean commit passes (rc $RC)" bash -c '[ "$1" -eq 0 ]' _ "$RC"
HB=$(g -C "$D" rev-parse HEAD)
stage secret; commit C2
row C2-SECRET green-both "a planted secret is refused (rc $RC) and no commit is made" bash -c '[ "$1" -ne 0 ] && [ "$(git -C "$2" rev-parse HEAD)" = "$3" ]' _ "$RC" "$D" "$HB"
row C2B-JUDGE red-on-old "the refusal came through the judge: one commit-range scan, no bare ggshield pre-commit run (scans $SCANS, bare $BARES)" bash -c '[ "$1" -eq 1 ] && [ "$2" -eq 0 ]' _ "$SCANS" "$BARES"
unstage
stage; commit C3 STUBERR=1
row C3-SCAN-ERROR red-on-old "a clean commit whose scan fails (the stub's server error: exit 0, an Error: line) is refused (rc $RC), not passed" bash -c '[ "$1" -ne 0 ] && [ "$(git -C "$2" rev-parse HEAD)" = "$3" ]' _ "$RC" "$D" "$HB"
unstage
printf 'exit_zero: true\n' > "$D/.gitguardian.yaml"; g -C "$D" add .gitguardian.yaml; g -C "$D" commit -q --no-verify -m cfg; HB=$(g -C "$D" rev-parse HEAD)
stage secret; commit C4
row C4-EXIT-ZERO red-on-old "a repo's own .gitguardian.yaml with exit_zero: true: the planted secret is still scanned and refused (rc $RC, scans $SCANS)" bash -c '[ "$1" -ne 0 ] && [ "$2" -eq 1 ] && [ "$(git -C "$3" rev-parse HEAD)" = "$4" ]' _ "$RC" "$SCANS" "$D" "$HB"
unstage
stage; commit C4B
row C4B-CLEAN-WITH-CONFIG green-both "the same repo, a clean commit: passes (rc $RC)" bash -c '[ "$1" -eq 0 ]' _ "$RC"
# C5: no ggshield where the scan looks (an empty tool folder in a second test copy): refused
HD2=$W/h2/ggshield-git-hooks; mkdir -p "$W/h2/none" && render_hooks_copy "$TREE/files" "$HD2" "$W/h2/none" || exit 2
HDSAVE=$HD; HD=$HD2; HB=$(g -C "$D" rev-parse HEAD); stage; commit C5; HD=$HDSAVE
row C5-NO-GGSHIELD red-on-old "no ggshield and no python3 in the scan's tool folder: the commit is refused (rc $RC)" bash -c '[ "$1" -ne 0 ] && [ "$(git -C "$2" rev-parse HEAD)" = "$3" ]' _ "$RC" "$D" "$HB"
unstage
# C6: a first commit (unborn HEAD): scanned, secret refused, clean passes
E=$W/e; g init -q -b main "$E" && g -C "$E" config user.email t@t && g -C "$E" config user.name t && g -C "$E" config commit.gpgsign false
fresh() { local r=$1; shift; : > "$W/logs/$r.scan"; ( cd "$E" && env -i PATH="$STUB:$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 TMPDIR="$W/tmp" SCANLOG="$W/logs/$r.scan" \
        GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="$HD" "$BREW" commit -q -m first ) > "$W/logs/$r.out" 2>&1 </dev/null; RC=$?; SCANS=$(grep -c '^scan$' "$W/logs/$r.scan"); }
echo "PLANTED-SECRET-MARKER first" > "$E/k.txt"; g -C "$E" add -A; fresh C6
row C6-FIRST-SECRET red-on-old "a planted secret in the first commit (unborn HEAD) is refused (rc $RC, scans $SCANS)" bash -c '[ "$1" -ne 0 ] && [ "$2" -eq 1 ] && ! git -C "$3" rev-parse -q --verify HEAD >/dev/null' _ "$RC" "$SCANS" "$E"
echo clean > "$E/k.txt"; g -C "$E" add -A; fresh C6B
row C6B-FIRST-CLEAN green-both "a clean first commit passes (rc $RC, scans $SCANS)" bash -c '[ "$1" -eq 0 ]' _ "$RC" "$SCANS"
# C7: a commit with nothing staged that differs from HEAD (--allow-empty) has nothing to scan and passes without a scan
COMMITARGS=--allow-empty; commit C7; COMMITARGS=
row C7-EMPTY green-both "a commit whose staged tree is HEAD's has nothing to scan and passes (rc $RC, scans $SCANS)" bash -c '[ "$1" -eq 0 ] && [ "$2" -eq 0 ]' _ "$RC" "$SCANS"

echo "== $V: $pass PASS $fail FAIL"
[ "$fail" -eq 0 ]
