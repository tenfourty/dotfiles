#!/bin/bash
# test-r23.sh -- round 23 rows: the scan covers only the commits a push sends when the remote's tip for the pushed ref is not fetched (9 Dec 2026).
#   bash test-r23.sh r23 [WORKDIR]   this tree: every row PASS.  Run it against an older scan to see the [red-on-old] rows FAIL.
# The scan excludes the remote's tips by sha, and only those present locally. A tip that is not fetched excludes nothing, so the commits
# the remote already holds were scanned as if pushed. The scan now refuses a push whose remote sha for a pushed ref is not here, and says to fetch.
# Runs the hook folder's ggshield-prepush-scan (a test copy) with a stub ggshield that finds FAKESECRET. No sudo, no install; WORKDIR must be empty.
V=${1:?r23}
SRC=$(cd "$(dirname "$0")" && pwd -P)
W=${2:-/private/tmp/qd-scratch/prepush-r23/run/t-$V}
[ "$(id -u)" -ne 0 ] || { echo "run as the user, not root" >&2; exit 2; }
mkdir -p "$W" && [ -z "$(ls -A "$W")" ] || { echo "WORKDIR $W must be empty" >&2; exit 2; }
TREE=$SRC
pass=0; fail=0
ok() { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
GITPATH=/opt/homebrew/bin:/usr/bin:/bin
g() { env -i PATH=$GITPATH HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 git "$@"; }
row() { local r=$1 t=$2 d=$3; shift 3; if "$@"; then ok "$r [$t] ($V) $d"; else bad "$r [$t] ($V) $d"; fi; }
STUB=$W/stub; mkdir -p "$STUB" "$W/logs" "$W/tmp"
cat > "$STUB/ggshield" <<'PYEOF'
#!/usr/bin/env python3
import sys, re, json, subprocess
a = sys.argv[1:]
if a[:1] == ["--version"]:
    print("ggshield, version 1.57.0"); sys.exit(0)
commits = subprocess.run(["git", "rev-list", *a[-1].split(), "--"], capture_output=True, text=True, check=True).stdout.split()
scans, tot = [], 0
for c in commits:
    out = subprocess.run(["git", "show", c, "--raw", "-z", "--patch"], capture_output=True).stdout
    n = 0; ents = []
    for ch in re.split(rb"(?:^|\n|\0)diff --git ", out)[1:]:
        m = re.search(rb"(?m)^\+\+\+ b/(.*)$", ch) or re.search(rb"(?m)^--- a/(.*)$", ch)
        hit = bool(m and any(b"FAKESECRET" in l for l in ch[m.end():].split(b"\n") if l.startswith(b"+")))
        if m: ents.append({"filename": m.group(1).rstrip(b"\t").decode(), "total_incidents": int(hit), "incidents": [{"type": "Fake"}] if hit else []})
        if hit: n = 1
    tot += n
    scans.append({"type": "commit", "id": c, "total_incidents": n, "entities_with_incidents": ents})
print(json.dumps({"type": "commit-range", "total_incidents": tot, "scans": scans}))
sys.exit(1 if tot else 0)
PYEOF
chmod 755 "$STUB/ggshield"
HD=$W/h/ggshield-git-hooks
mkdir -p "$W/h" && . "$SRC/render-test-scan.sh" && render_hooks_copy "$TREE/files" "$HD" "$STUB:/usr/local/bin:/usr/bin" || exit 2
commit() { g -C "$D" add -A && g -C "$D" commit -q -m "$1"; }
# fx NAME SECRETINBASE: the remote holds B (pushed from D) and R (pushed from a second clone, never fetched into D); D then adds L on top of B.
fx() {
    D=$W/$1; URL=$W/$1.git; O=$W/$1-other
    g init -q -b main --bare "$URL" && g init -q -b main "$D" && g -C "$D" config user.email t@t && g -C "$D" config user.name t \
        && g -C "$D" config commit.gpgsign false && g -C "$D" remote add origin "$URL" || return 1
    if [ "$2" = secret ]; then echo FAKESECRET > "$D/old.txt"; else echo base > "$D/old.txt"; fi
    commit B; BASE=$(g -C "$D" rev-parse HEAD); g -C "$D" push -q origin main
    g clone -q "$URL" "$O" && g -C "$O" config user.email t@t && g -C "$O" config user.name t && g -C "$O" config commit.gpgsign false \
        && echo r > "$O/r.txt" && g -C "$O" add -A && g -C "$O" commit -q -m R && g -C "$O" push -q origin main || return 1
    REM=$(g -C "$O" rev-parse HEAD)
    echo new > "$D/new.txt"; commit L; LOC=$(g -C "$D" rev-parse HEAD)
}
scan() { # ROW: the scan in $D with the ref line main: LOC over REM on stdin; sets RC
    local row; row=$(printf %s "$1" | tr -c 'A-Za-z0-9._-' _)
    rm -f "$STUB/calls"
    ( cd "$D" && printf 'refs/heads/main %s refs/heads/main %s\n' "$LOC" "$REM" | env -i PATH="$STUB:$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null \
        GIT_TERMINAL_PROMPT=0 TMPDIR="$W/tmp" sh "$HD/ggshield-prepush-scan" origin "$URL" ) > "$W/logs/$row.out" 2>&1 </dev/null
    RC=$?; }
said() { grep -q -- "$2" "$W/logs/$(printf %s "$1" | tr -c 'A-Za-z0-9._-' _).out"; }
passed() { [ "$RC" -eq 0 ]; }
refused() { [ "$RC" -ne 0 ]; }
refused_for() { refused && said "$1" "$2"; }
passed_for() { passed && said "$1" "$2"; }

# U1: a secret in a commit the remote already holds (B), the remote tip R not fetched: the push is refused for the unfetched tip, not for B's secret
fx u1 secret || { echo "fixture u1 failed" >&2; exit 2; }
scan U1
row U1-UNFETCHED-SECRET-IN-REMOTE-COMMIT red-on-old "remote tip not fetched, secret only in a commit the remote has: refused, and the message says to fetch" refused_for U1 "fetch"
row U1b-NOT-SCANNED-AS-PUSHED red-on-old "that already-pushed commit B is not scanned as part of the push (no 'scanning 2 commit')" bash -c '! grep -q "scanning 2 commit" "$1"' _ "$W/logs/U1.out"
# U2: the same, no secret anywhere: still refused (fail closed), never passed with the remote's commits counted as sent
fx u2 clean
scan U2
row U2-UNFETCHED-CLEAN red-on-old "remote tip not fetched, nothing secret: refused with the fetch message (fail closed)" refused_for U2 "fetch"
# U3: after the fetch the tip is here: B and R are excluded, only L is scanned, and the secret in B does not matter
g -C "$D" fetch -q origin main
scan U3
row U3-FETCHED green-both "after 'git fetch origin main': passes, scans 1 commit (L only), the secret in B is not counted" passed_for U3 "scanning 1 commit"
# U4: a new branch (remote sha all zeros) is not touched by the new refusal
fx u4 clean
( cd "$D" && printf 'refs/heads/feat %s refs/heads/feat %s\n' "$LOC" 0000000000000000000000000000000000000000 | env -i PATH="$STUB:$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null \
    GIT_TERMINAL_PROMPT=0 TMPDIR="$W/tmp" sh "$HD/ggshield-prepush-scan" origin "$URL" ) > "$W/logs/U4.out" 2>&1 </dev/null; RC=$?
row U4-NEW-BRANCH green-both "a new branch (remote sha zero) is not refused for an unfetched tip of another branch (clean, so the wider scan passes)" passed
echo "== $V: $pass PASS $fail FAIL"
[ "$fail" -eq 0 ]
