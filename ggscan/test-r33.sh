#!/bin/bash
# test-r33.sh -- round 33 rows (18 Dec 2026, embargoed). One section per item; each item adds its rows here.
#   bash test-r33.sh r33 [WORKDIR]            this tree: every row PASS
#   TREE=<an older ggscan folder> bash test-r33.sh old [WORKDIR]    the same rows against that tree: the [red-on-old] rows FAIL
# C  (runcove-0cn27.256.2) the commit-time scan runs through the push scan's judge with the pinned empty config and refuses on any error:
#    C1 a clean commit passes; C2 a planted secret is refused; C3 a scan error (the stub's server error: exit 0 with an Error: line) is refused [red-on-old];
#    C4 a repo's own .gitguardian.yaml with exit_zero: true still gets scanned and refused [red-on-old]; C5 no ggshield in the tool folder refuses [red-on-old];
#    C6 a first commit (unborn HEAD) is scanned and a planted secret refused; C7 an empty commit (tree equals HEAD's) passes with no scan
# H  (runcove-0cn27.256.8) a half-config (hook.ggscan.event without hook.ggscan.command) in the system git file or ~/.gitconfig: before the install a push to a
#    file:// remote never lands unscanned (H0-H2); apply-user.sh leaves neither key (H3, as since round 27) and the pushes are scanned once and refused or pass (H4-H5);
#    with no /etc/gitconfig at all a planted secret still never lands (H6). The real /opt/homebrew/etc/gitconfig is never touched: a scratch file stands in for it.
# O  (runcove-0cn27.256.10) the hook's stdout closed (>&-) or a full non-blocking pipe: a clean push passes [red-on-old] (O1), a planted secret is still refused (O2).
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
row C2W-WORDING red-on-r33 "a refused commit is called a commit, never a push (round 34)" bash -c 'grep -q "so the commit is refused" "$1" && ! grep -q "push" "$1"' _ "$W/logs/C2.out"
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

# C8/C9 (security's condition for the round-33 install): `git commit -a` and `git commit <path>` run pre-commit against git's TEMPORARY index (GIT_INDEX_FILE, which the
# scan keeps through _ggshield_keep). The planted secret is ONLY in the working tree of a tracked file (nothing staged), so a scan of the real index would see nothing.
# CM: the same two commits through a test copy whose staged tree is HEAD's tree (the scan sees the real index, with nothing of the commit's own staged state): the secret lands (rc 0), which is what C8/C9 guard
# against (mutation check). NOTE: dropping GIT_INDEX_FILE from the scan's _ggshield_keep list is NOT the mutation that matters: that list only builds the judge's and ggshield's
# environment, while `git write-tree` runs in the scan's own environment and inherits the variable; measured, the rows stay green without it (rc 1, refused). Likewise a write-tree that ignores GIT_INDEX_FILE fails closed (git cannot write that index as a tree: refused).
HD3=$W/h3/ggshield-git-hooks; mkdir -p "$W/h3" && render_hooks_copy "$TREE/files" "$HD3" "$STUB:/usr/local/bin:/usr/bin" || exit 2
if [ "$(grep -c '_ggshield_sttree=$(git write-tree </dev/null 2>/dev/null)' "$HD3/ggshield-prepush-scan")" = 1 ]; then
    sed "s|_ggshield_sttree=\$(git write-tree </dev/null|_ggshield_sttree=\$(git rev-parse 'HEAD^{tree}' </dev/null|" "$HD3/ggshield-prepush-scan" > "$HD3/scan.mut" && cat "$HD3/scan.mut" > "$HD3/ggshield-prepush-scan" && rm -f "$HD3/scan.mut"
    MUT=ok
else MUT=nowritetree; fi
wtonly() { echo "PLANTED-SECRET-MARKER wt $cn" >> "$D/a.txt"; }   # a tracked file changed in the working tree only: not staged
for k in a:-a p:a.txt; do
    id=${k%%:*}; args=${k#*:}; [ "$id" = a ] && lab='git commit -a' || lab='git commit a.txt'
    HB=$(g -C "$D" rev-parse HEAD); wtonly; COMMITARGS=$args; commit "C8$id"; COMMITARGS=
    row "C8$id-WT-ONLY" green-both "$lab with the secret only in the working tree (temporary index): refused (rc $RC, scans $SCANS), no commit" bash -c '[ "$1" -ne 0 ] && [ "$2" -eq 1 ] && [ "$(git -C "$3" rev-parse HEAD)" = "$4" ]' _ "$RC" "$SCANS" "$D" "$HB"
    g -C "$D" checkout -q -- a.txt
    HDSAVE=$HD; HD=$HD3; HB=$(g -C "$D" rev-parse HEAD); wtonly; COMMITARGS=$args; commit "CM$id"; COMMITARGS=; HD=$HDSAVE
    row "CM$id-MUTATION" green-both "mutation check, $lab with the staged tree taken as HEAD's ($MUT): the secret LANDS (rc $RC), so C8$id is sensitive to it" bash -c '[ "$1" = ok ] && [ "$2" -eq 0 ] && [ "$(git -C "$3" rev-parse HEAD)" != "$4" ]' _ "$MUT" "$RC" "$D" "$HB"
    g -C "$D" reset -q --hard HEAD~1 2>/dev/null; g -C "$D" reset -q --hard "$HB"
done

# ---- H: runcove-0cn27.256.8: a half-config (hook.ggscan.event without hook.ggscan.command) in Homebrew git's system file or ~/.gitconfig is never left behind by
# apply-user.sh, and a push to a file:// remote with that half-config is scanned or refused, never passed unscanned. The real /opt/homebrew/etc/gitconfig is not touched:
# a scratch file stands in for it (GIT_CONFIG_SYSTEM, as in test-r27.sh), and ETCSC for the root-owned /etc/gitconfig.
OLDHOME=${INPUTS:-${TMPDIR:-/tmp}/ggscan-inputs-r6}
[ -f "$OLDHOME/zshenv.orig" ] || sh "$SRC/fixtures-r6/make-inputs.sh" "$OLDHOME" || { echo "cannot build the fake home inputs in $OLDHOME" >&2; exit 2; }
mkhome() { H=$W/$1; mkdir -p "$H/Library/LaunchAgents" "$H/Library/Application Support/ggshield"
    cp -p "$OLDHOME/zshenv.orig" "$H/.zshenv"; sed "s|$OLDHOME/fakehome|$H|g" "$OLDHOME/plist.orig" > "$H/Library/LaunchAgents/dev.runcove.git-hookspath.plist"; cp -p "$OLDHOME/gitconfig.orig" "$H/.gitconfig"
    SG=$W/sysgc-$1; printf '[credential]\n\thelper = osxkeychain\n' > "$SG"; }
ETCSC=$W/etc-gitconfig; printf '# BEGIN ggshield-prepush\n[hook "ggscan"]\n\tevent = pre-push\n\tcommand = %s/ggshield-prepush-scan\n# END ggshield-prepush\n' "$HD" > "$ETCSC"
ETCOPT=; ! grep -q -- '--etc-gitconfig' "$TREE/apply-user.sh" || ETCOPT="--etc-gitconfig $ETCSC"
apply() { sh "$TREE/apply-user.sh" --prefix "$HD" --home "$H" --no-launchctl --system-gits "$BREW" --git-env GIT_CONFIG_SYSTEM="$SG" $ETCOPT > "$W/$1.log" 2>&1 </dev/null; }
URL=$W/rem.git; PD=$W/pd
g init -q -b main --bare "$URL" && g init -q -b main "$PD" && g -C "$PD" config user.email t@t && g -C "$PD" config user.name t && g -C "$PD" config commit.gpgsign false \
    && g -C "$PD" remote add origin "$URL" && echo base > "$PD/a.txt" && g -C "$PD" add -A && g -C "$PD" commit -q --no-verify -m base && g -C "$PD" push -q --no-verify origin main || { echo "H fixture failed" >&2; exit 2; }
pn=0
# hpush ROW [secret]: one new commit on main (no hooks run for the commit itself), then a push to file://$URL from a cleared environment holding HOME=$H and the scratch system file; sets RC, SCANS, MOVED
hpush() { local r=$1; pn=$((pn+1)); : > "$W/logs/$r.scan"; g -C "$PD" reset -q --hard origin/main
    if [ "${2:-}" = secret ]; then echo "PLANTED-SECRET-MARKER h$pn" > "$PD/h$pn.txt"; else echo "h$pn" > "$PD/h$pn.txt"; fi
    g -C "$PD" add -A && g -C "$PD" commit -q --no-verify -m "h$pn"; HB=$(g -C "$URL" rev-parse refs/heads/main)
    ( cd "$PD" && g remote set-url origin "file://$URL" && env -i PATH="$STUB:$GITPATH" HOME="$H" TMPDIR="$W/tmp" SCANLOG="$W/logs/$r.scan" GIT_TERMINAL_PROMPT=0 GIT_CONFIG_SYSTEM="$SG" "$BREW" push origin main ) > "$W/logs/$r.out" 2>&1 </dev/null
    RC=$?; SCANS=$(grep -c '^scan$' "$W/logs/$r.scan"); HA=$(g -C "$URL" rev-parse refs/heads/main); MOVED=no; [ "$HB" = "$HA" ] || MOVED=yes; }
halfcfg() { git config --file "$H/.gitconfig" hook.ggscan.event pre-push; git config --file "$SG" hook.ggscan.event pre-push; }
aborted() { grep -q 'must be configured' "$W/logs/$1.out"; }
# H1: before the install, with the half-config in both files: a secret never goes out unscanned (it is refused, or scanned and refused), a clean push is scanned or refused
mkhome h1; halfcfg
row H0-PRECONDITION green-both "the fixture has hook.ggscan.event and no hook.ggscan.command in the system file and ~/.gitconfig" bash -c 'for f in "$1" "$2"; do git config --file "$f" --get-all hook.ggscan.event >/dev/null && ! git config --file "$f" --get-all hook.ggscan.command >/dev/null 2>&1 || exit 1; done' _ "$H/.gitconfig" "$SG"
hpush H1 secret
row H1-HALF-SECRET green-both "half-config, NOT yet installed: a push of a planted secret to a file:// remote never lands (rc $RC, $SCANS scan(s), remote moved: $MOVED)" bash -c '[ "$1" -ne 0 ] && [ "$2" = no ]' _ "$RC" "$MOVED"
hpush H2
row H2-HALF-CLEAN green-both "half-config, NOT yet installed: a clean push is scanned (then landed) or refused, never landed with 0 scans (rc $RC, $SCANS scan(s), remote moved: $MOVED)" bash -c '[ "$3" = no ] || [ "$2" -ge 1 ]' _ "$RC" "$SCANS" "$MOVED"
# H3: apply-user.sh removes the lone event from both files (and leaves neither key), then the same pushes are scanned: clean passes once, a secret is refused
apply h1; ARC=$?
row H3-APPLY-REMOVES green-both "apply-user.sh (rc $ARC) leaves neither hook.ggscan.event nor hook.ggscan.command in ~/.gitconfig or the system file" bash -c '[ "$3" -eq 0 ] && ! git config --file "$1" --get-regexp "^hook[.]ggscan[.]" >/dev/null 2>&1 && ! git config --file "$2" --get-regexp "^hook[.]ggscan[.]" >/dev/null 2>&1' _ "$H/.gitconfig" "$SG" "$ARC"
hpush H4
row H4-AFTER-CLEAN green-both "after the install: a clean push to a file:// remote is scanned once and lands, no abort (rc $RC, $SCANS scan(s))" bash -c '[ "$1" -eq 0 ] && [ "$2" -eq 1 ] && [ "$3" = yes ]' _ "$RC" "$SCANS" "$MOVED"
hpush H5 secret
row H5-AFTER-SECRET green-both "after the install: a planted secret is scanned once and refused with the scan's message, not the abort (rc $RC, $SCANS scan(s), remote moved: $MOVED)" bash -c '[ "$1" -ne 0 ] && [ "$2" -eq 1 ] && [ "$3" = no ]' _ "$RC" "$SCANS" "$MOVED"
# H6: the half-config is only the event, with a command-less system file that has no include (a Homebrew git on a Mac whose /etc/gitconfig is absent): still never unscanned
mkhome h6; halfcfg; rm -f "$ETCSC"
apply h6; ARC=$?
hpush H6 secret
row H6-NO-ETC-SECRET green-both "no /etc/gitconfig at all (apply rc $ARC): a planted secret never lands (rc $RC, $SCANS scan(s), remote moved: $MOVED)" bash -c '[ "$1" -ne 0 ] && [ "$2" = no ]' _ "$RC" "$MOVED"

# ---- O: runcove-0cn27.256.10: the verdict comes from the scan, not from being able to print. With the hook's STDOUT closed (>&-) or a full non-blocking pipe, a clean push
# passes and a planted secret is still refused (before round 33 bash kept a failed echo's text in its buffer, a $(...) child flushed it into the judge's verdict, and a clean
# push was refused). A closed or full STDERR is r27's F rows. The scan is run as git runs it: ref line on stdin, remote name and URL as arguments.
O=$W/o; OURL=$W/o.git
g init -q -b main --bare "$OURL" && g init -q -b main "$O" && g -C "$O" config user.email t@t && g -C "$O" config user.name t && g -C "$O" config commit.gpgsign false && g -C "$O" remote add origin "$OURL" \
    && echo base > "$O/a.txt" && g -C "$O" add -A && g -C "$O" commit -q --no-verify -m B && g -C "$O" push -q --no-verify origin main || { echo "O fixture failed" >&2; exit 2; }
OB=$(g -C "$O" rev-parse HEAD)
on=0; ZERO=0000000000000000000000000000000000000000
# addo [secret]: one new commit directly on the base commit; sets LOC
addo() { on=$((on+1)); g -C "$O" checkout -q -B work "$OB" || return 1; if [ "${1:-}" = secret ]; then echo "PLANTED-SECRET-MARKER $on" > "$O/p$on.txt"; else echo "k$on" > "$O/k$on.txt"; fi
    g -C "$O" add -A && g -C "$O" commit -q --no-verify -m "k$on" && LOC=$(g -C "$O" rev-parse HEAD); }
cat > "$W/fullpipe.py" <<'PYEOF'
import os, sys, fcntl, subprocess
which, cmd = sys.argv[1], sys.argv[2:]
r, w = os.pipe()
fcntl.fcntl(w, fcntl.F_SETFL, os.O_NONBLOCK)
for size in (65536, 4096, 1):
    try:
        while True: os.write(w, b"x" * size)
    except BlockingIOError: pass
streams = {"1": {"stdout": w, "stderr": subprocess.DEVNULL}, "2": {"stderr": w, "stdout": subprocess.DEVNULL}}[which]
sys.exit(subprocess.run(cmd, **streams).returncode)
PYEOF
# ohook ROW MODE: MODE = o-closed (stdout closed, stderr to a file) | o-full (stdout a full non-blocking pipe, stderr to a file); sets RC, SCANS and the stderr text in logs/ROW.err
ohook() { local r=$1 m=$2; : > "$W/logs/$r.scan"
    local base=(env -i PATH="$STUB:$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 TMPDIR="$W/tmp" SCANLOG="$W/logs/$r.scan" sh "$HD/ggshield-prepush-scan" origin "$OURL")
    cd "$O" || return 2
    case $m in
    o-closed) printf 'refs/heads/feat %s refs/heads/feat %s\n' "$LOC" "$ZERO" | "${base[@]}" >&- 2>"$W/logs/$r.err" ;;
    o-full) printf 'refs/heads/feat %s refs/heads/feat %s\n' "$LOC" "$ZERO" | python3 -I "$W/fullpipe.py" 1 "${base[@]}" 2>"$W/logs/$r.err" ;;
    esac
    RC=$?; SCANS=$(grep -c '^scan$' "$W/logs/$r.scan"); cd "$W" || return 2; }
for m in o-closed o-full; do
    addo; ohook "O1-$m" "$m"
    row "O1-CLEAN-$m" red-on-old "stdout $m: a clean push passes (rc $RC, $SCANS scan), not refused by a failed print" bash -c '[ "$1" -eq 0 ] && [ "$2" -eq 1 ]' _ "$RC" "$SCANS"
    addo secret; ohook "O2-$m" "$m"
    row "O2-SECRET-$m" green-both "stdout $m: a planted secret is still refused (rc $RC, $SCANS scan), never rc 0" bash -c '[ "$1" -ne 0 ] && [ "$2" -eq 1 ]' _ "$RC" "$SCANS"
done
echo "== $V: $pass PASS $fail FAIL"
[ "$fail" -eq 0 ]
