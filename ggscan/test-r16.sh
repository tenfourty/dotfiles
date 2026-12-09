#!/bin/bash
# test-r16.sh -- round 16 rows (the three blockers and the nits of the round 15 review, designs/prepush-r15-review.md).
#   bash test-r16.sh r16 [WORKDIR]      this tree: every row PASS
#   bash test-r16.sh r15snap [WORKDIR]  the round-15 snapshot (~/.local/share/ggshield-hooks-src.r15): rows tagged [red-on-r15] MUST FAIL,
#                                       rows tagged [green-both] pass on both
# ONLY="F1 F2 F3 F4" runs sections. No sudo, no install; WORKDIR must not exist or be empty; nothing is deleted.
#   F1  the GIT_DIR git gives the hook is kept (r15 unset it): a scan started from a directory that is not the repo, a shallow decoy there, a linked worktree
#   F2  GIT_ATTR_SOURCE is the empty tree of the repository's own object format (r15 used the SHA-1 id): SHA-256 repositories, fail closed (the pieces-helper row is gone since round 18); r20: a clean SHA-256 push is REFUSED by main's judge (SHA-1 empty tree), the rows expect refusal
#   F3  the URL git hands the hook ($2) must be unchanged by `git ls-remote --get-url` (insteadOf / pushInsteadOf pointing ls-remote at a decoy)
#   F4  stale wording
# Rows named SCAN-* run the real scan file directly with the stub ggshield of test-r15.sh (logs what ITS git sees; a FAKESECRET line = an incident).
# Rows named PUSH-* run a real `git push` through the hooks folder (or the config hook) for BOTH /opt/homebrew/bin/git and /usr/bin/git.
V=${1:?r16 or r15snap}
SRC=$(cd "$(dirname "$0")" && pwd -P)
W=${2:-/private/tmp/qd-scratch/prepush-r16/run/t-$V}
case $V in
r16) TREE=$SRC ;;
r15snap) TREE=$(cd "$SRC/../ggshield-hooks-src.r15" && pwd -P) ;;
*) echo "r16 or r15snap" >&2; exit 2 ;;
esac
[ "$(id -u)" -ne 0 ] || { echo "run as the user, not root" >&2; exit 2; }
mkdir -p "$W" && [ -z "$(ls -A "$W")" ] || { echo "WORKDIR $W must be empty" >&2; exit 2; }
pass=0; fail=0
ok() { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
ONLY=${ONLY:-}
want() { [ -z "$ONLY" ] || case " $ONLY " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }
GITPATH=/opt/homebrew/bin:/usr/bin:/bin   # the PUSHING git and the test driver: the scan itself resets PATH to /usr/local/bin:/usr/bin:..., so its own git is never Homebrew's
g() { env -i PATH=$GITPATH HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 git "$@"; }
BREW=/opt/homebrew/etc/gitconfig; BREWSHA=$(shasum -a 256 < "$BREW" | cut -d" " -f1)   # round 3: taken at the start (it was a pinned sha that went stale when the live file changed); the guard asks that the suite did not touch it
nogrep() { ! grep -q "$1" "$2"; }   # PATTERN FILE: the text is not in the file
guard() { [ "$(shasum -a 256 < "$BREW" | cut -d' ' -f1)" = "$BREWSHA" ]; }
guard && ok "GUARD-pre ($V) real $BREW sha unchanged" || { bad "GUARD-pre ($V) real $BREW sha CHANGED"; exit 1; }
SHA1_EMPTY=4b825dc642cb6eb9a060e54bf8d69288fbee4904
KEYS=color.ui

# ---- the stub ggshield (the one of test-r15.sh)
STUB=$W/stub; mkdir -p "$STUB" "$W/logs" "$W/tmp"
. "$SRC/render-test-scan.sh"   # round 3: the installed scan has no tool-folder override; this suite runs a TEST COPY of the hook folder whose scan names the stub
render_hooks_copy "$TREE/files" "$W/hk-test" "$STUB:/usr/local/bin:/usr/bin" || exit 2
cat > "$STUB/ggshield" <<'PYEOF'
#!/usr/bin/env python3
import sys, os, re, json, subprocess
a = sys.argv[1:]
if a[:1] == ["--version"]:
    print("ggshield, version 1.57.0"); sys.exit(0)
L = os.environ["R15LOG"]; os.makedirs(L, exist_ok=True)
with open(L + "/env", "w") as f:
    for k, v in sorted(os.environ.items()):
        if k.startswith(("GIT_", "GG_")): f.write("ENV %s=%s\n" % (k, v))
    for k in os.environ["R15KEYS"].split():
        r = subprocess.run(["git", "config", "--get", k], capture_output=True, text=True)
        f.write("CFG %s=%s\n" % (k, r.stdout.strip() if r.returncode == 0 else "<unset>"))
rng = a[-1].split()
commits = subprocess.run(["git", "rev-list", *rng, "--"], capture_output=True, text=True, check=True).stdout.split()
scans, tot = [], 0
for c in commits:
    out = subprocess.run(["git", "show", c, "--raw", "-z", "--patch"], capture_output=True).stdout
    open(L + "/show-" + c, "wb").write(out)
    text = out.decode("utf-8", "replace"); n = 0; ents = []   # r20: one entry per document, clean files too, as the real ggshield lists them (main's judge compares them by name)
    for ch in re.split(r"(?:^|\n|\0)diff --git ", text)[1:]:
        m = re.search(r"(?m)^\+\+\+ b/(.*)$", ch) or re.search(r"(?m)^--- a/(.*)$", ch)
        hit = bool(m and any("FAKESECRET" in l for l in ch[m.end():].split("\n") if l.startswith("+")))
        if m: ents.append({"filename": m.group(1).rstrip("\t"), "total_incidents": int(hit), "incidents": [{"type": "Fake"}] if hit else []})
        if hit: n = 1
    tot += n
    scans.append({"type": "commit", "id": c, "total_incidents": n,
                  "entities_with_incidents": ents})
print(json.dumps({"type": "commit-range", "total_incidents": tot, "scans": scans}))
sys.exit(1 if tot else 0)
PYEOF
chmod 755 "$STUB/ggshield"
# a git that fails `hash-object` and is otherwise the real one
mkdir -p "$W/failbin"
printf '#!/bin/sh\ncase " $* " in *" hash-object "*) echo "fake: hash-object fails" >&2; exit 1 ;; esac\nexec /opt/homebrew/bin/git "$@"\n' > "$W/failbin/git"; chmod 755 "$W/failbin/git"
# the hooks folder of the PUSH rows: its pre-push runs this tree's scan
mkdir -p "$W/hooks"; printf '#!/bin/sh\nexec %s/ggshield-prepush-scan "$@"\n' "$W/hk-test" > "$W/hooks/pre-push"; chmod 755 "$W/hooks/pre-push"

# ---- SCAN-* fixtures: D (repo), URL (remote), LOC (pushed tip), REM (remote tip before), SSHA (the secret commit)
FMT=sha1
newrepo() { D=$W/$1; URL=$W/$1.git; g init -q --bare --object-format=$FMT "$URL" && g init -q -b main --object-format=$FMT "$D" && g -C "$D" config user.email t@t && g -C "$D" config user.name t \
    && g -C "$D" config commit.gpgsign false && g -C "$D" remote add origin "$URL"; }
commit() { g -C "$D" add -A && g -C "$D" commit -q -m "$1"; }
SEC=FAKESECRET
fx_basic() { newrepo "$1"; echo base > "$D/b.txt"; commit B; REM=$(g -C "$D" rev-parse HEAD); g -C "$D" push -q origin main
    echo $SEC > "$D/s.txt"; commit S; SSHA=$(g -C "$D" rev-parse HEAD); echo clean > "$D/c.txt"; commit C; LOC=$(g -C "$D" rev-parse HEAD); }
fx_hide() { newrepo "$1"; echo base > "$D/b.txt"; commit B; REM=$(g -C "$D" rev-parse HEAD); g -C "$D" push -q origin main
    echo $SEC > "$D/s.txt"; commit S; SSHA=$(g -C "$D" rev-parse HEAD); g -C "$D" rm -q s.txt; echo clean > "$D/c.txt"; commit C; LOC=$(g -C "$D" rev-parse HEAD); }
scan() { # ROW CWD [NAME=val ...]: the real scan run in CWD with the pushed ref line on stdin, the stub ggshield first on PATH; sets RC
    local row=$1 cwd=$2; shift 2
    ( cd "$cwd" && printf 'refs/heads/main %s refs/heads/main %s\n' "$LOC" "$REM" | env -i PATH="$STUB:$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null \
        GIT_TERMINAL_PROMPT=0 R15LOG="$W/logs/$row" R15KEYS="$KEYS" "$@" sh "${HK:-$W/hk-test}/ggshield-prepush-scan" origin "$URL" ) > "$W/logs/$row.out" 2>&1 </dev/null
    RC=$?; }
ran() { [ -f "$W/logs/$1/env" ]; }
val() { ran "$1" && grep -qxF "ENV $2=$3" "$W/logs/$1/env"; }
found() { [ "$RC" -ne 0 ] && ran "$1" && grep -q 'a secret:' "$W/logs/$1.out"; }          # refused because the stub's git show found the secret
cleanpass() { [ "$RC" -eq 0 ] && ran "$1" && grep -q 'no secrets found' "$W/logs/$1.out"; }  # the scan reached the stub and passed
judgerefused() { [ "$RC" -ne 0 ] && ran "$1" && grep -q "git show failed (exit 128) in predicting ggshield's documents" "$W/logs/$1.out" && grep -q 'the push is refused' "$W/logs/$1.out" && ! grep -q 'no secrets found' "$W/logs/$1.out"; }  # the judge's empty-tree item: SHA-256 refused
urlrefused() { [ "$RC" -ne 0 ] && ! ran "$1" && grep -q 'is rewritten by a url' "$W/logs/$1.out"; }
treerefused() { [ "$RC" -ne 0 ] && ! ran "$1" && grep -q 'cannot work out the empty tree' "$W/logs/$1.out"; }
row() { local r=$1 t=$2 d=$3; shift 3; if "$@"; then ok "$r [$t] ($V) $d"; else bad "$r [$t] ($V) $d"; fi; }

# ---- PUSH-* helper: a real git push through this tree's scan. e2e CASE GITBIN SEC [GLOBALCFG]; sets RC, T, HAS_S (commits on the remote touching s.txt),
# SAME (remote main == repo main). CASES: plain | decoy | elsewhere | wt (hooks-folder route) | cfgwt (config-hook route, linked worktree)
NPUSH=0
e2e() {
    local c=$1 gb=$2 sec=$3 gcg=${4:-/dev/null}; NPUSH=$((NPUSH+1)); T=$W/push$NPUSH; mkdir -p "$T"
    local hk=(-c core.hooksPath="$W/hooks")
    [ "$c" = cfgwt ] && hk=(-c core.hooksPath=/dev/null -c hook.ggscan.event=pre-push -c "hook.ggscan.command=$W/hk-test/ggshield-prepush-scan")
    pg() { env -i PATH="$STUB:$(dirname "$gb"):/usr/bin:/bin" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$gcg" GIT_TERMINAL_PROMPT=0 R15LOG="$T/log" R15KEYS=color.ui \
        "$gb" "${hk[@]}" -c user.name=t -c user.email=t@t -c protocol.file.allow=always "$@"; }
    local off=; [ "$FMT" = sha256 ] && off=--object-format=sha256
    pg init -q --bare $off "$T/remote.git"; pg init -q -b main $off "$T/repo"; cd "$T/repo" || return 1; pg remote add origin "$T/remote.git"
    echo base > b.txt; pg add b.txt; pg commit -qm B; pg -c core.hooksPath=/dev/null -c hook.ggscan.enabled=false push -q origin main
    local br=main
    case $c in
    cfgwt) pg worktree add -q "$T/wt" -b wtb; br=wtb; cd "$T/wt" || return 1; echo "$sec" > s.txt; pg add s.txt; pg commit -qm X; pg push origin wtb ;;
    *)  echo "$sec" > s.txt; pg add s.txt; pg commit -qm S; pg rm -q s.txt; echo clean > c.txt; pg add c.txt; pg commit -qm C
        case $c in
        plain) pg push origin main ;;
        wt) pg worktree add -q "$T/wt" -b wtb; br=wtb; cd "$T/wt" || return 1; echo more >> c.txt; pg commit -qam W; pg push origin wtb ;;
        elsewhere) mkdir "$T/else"; cd "$T/else" || return 1; pg --git-dir="$T/repo/.git" push origin main ;;
        decoy) pg clone -q --depth 1 "file://$T/repo" "$T/decoy"; cd "$T/decoy" || return 1; pg --git-dir="$T/repo/.git" push origin main ;;
        esac ;;
    esac > "$T/out" 2>&1 </dev/null
    RC=$?; HOOKRAN=0; grep -q '^ggshield:' "$T/out" && HOOKRAN=1
    HAS_S=$(pg --git-dir="$T/remote.git" log --format=%h "$br" -- s.txt 2>/dev/null | wc -l | tr -d ' ')
    SAME=0; [ "$(pg --git-dir="$T/remote.git" rev-parse -q --verify "$br" 2>/dev/null)" = "$(pg --git-dir="$T/repo/.git" rev-parse -q --verify "$br" 2>/dev/null)" ] && SAME=1
    cd "$W" || return 1
}
p_refused() { [ "$RC" -ne 0 ] && [ "$HAS_S" -eq 0 ] && [ "$HOOKRAN" -eq 1 ]; }       # refused by the hook (it printed), and the secret did not reach the remote
p_judgerefused() { p_refused && grep -q "git show failed (exit 128) in predicting ggshield's documents" "$T/out" && ! grep -q 'no secrets found' "$T/out"; }  # refused by the judge for the SHA-256 empty tree, nothing delivered
p_passed() { [ "$RC" -eq 0 ] && [ "$SAME" -eq 1 ] && [ "$HOOKRAN" -eq 1 ]; }       # the hook ran and the push went through
GITS="/opt/homebrew/bin/git /usr/bin/git"
tag() { case $1 in /usr/bin/git) echo apple ;; *) echo brew ;; esac; }

# a clean one-commit push to a fresh bare repository, three ways of naming it. f3clean MODE GITBIN; sets RC, SAME
f3clean() {
    local mode=$1 gb=$2 gcg=/dev/null ru="$W/f3-$mode-$(tag "$gb")/target.git" extra=() T=$W/f3-$mode-$(tag "$gb"); mkdir -p "$T"
    pg() { env -i PATH="$STUB:$(dirname "$gb"):/usr/bin:/bin" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=$gcg GIT_TERMINAL_PROMPT=0 R15LOG="$T/log" R15KEYS=color.ui \
        "$gb" -c core.hooksPath="$W/hooks" -c user.name=t -c user.email=t@t "${extra[@]}" "$@"; }
    pg init -q --bare "$T/target.git"; pg init -q -b main "$T/repo"; cd "$T/repo" || return 1
    echo base > b.txt; pg add b.txt; pg commit -qm B; pg -c core.hooksPath=/dev/null push -q "$T/target.git" main
    echo clean > c.txt; pg add c.txt; pg commit -qm C
    case $mode in
    usual) printf '[url "%s"]\n\tinsteadOf = https://example.invalid/r.git\n' "$T/target.git" > "$T/g.gl"; gcg=$T/g.gl; ru=https://example.invalid/r.git ;;
    callerc) extra=(-c "url.$T/target.git.insteadOf=https://example.invalid/r.git"); ru=https://example.invalid/r.git ;;
    relative) ru=../target.git ;;
    esac
    pg remote add origin "$ru"
    pg push origin main > "$T/out" 2>&1 </dev/null; RC=$?; HOOKRAN=0; grep -q '^ggshield:' "$T/out" && HOOKRAN=1
    SAME=0; [ "$(pg --git-dir="$T/target.git" rev-parse -q --verify main 2>/dev/null)" = "$(pg rev-parse main)" ] && SAME=1
    cd "$W" || return 1
}

# ================= F1: GIT_DIR kept
if want F1; then
fx_hide f1a; g clone -q --depth 1 "file://$D" "$W/f1a-decoy"; [ "$(wc -l < "$W/f1a-decoy/.git/shallow")" -eq 1 ] || bad "F1 fixture: decoy not shallow"
scan SCAN-F1-DECOY "$W/f1a-decoy" GIT_DIR="$D/.git"
row SCAN-F1-DECOY red-on-r15 "GIT_DIR names the repo the push reads from, the working directory is a shallow decoy: the repo is read, S is found (r15 read the decoy and passed the secret)" found SCAN-F1-DECOY
fx_basic f1b; mkdir "$W/f1b-else"
scan SCAN-F1-ELSEWHERE "$W/f1b-else" GIT_DIR="$D/.git"
row SCAN-F1-ELSEWHERE red-on-r15 "GIT_DIR names the repo, the working directory is an unrelated directory: the repo is read and the scan runs (r15 refused: not a git repository)" found SCAN-F1-ELSEWHERE
row SCAN-F1-VALUE red-on-r15 "the stub's git still has the caller's GIT_DIR" val SCAN-F1-ELSEWHERE GIT_DIR "$D/.git"
fx_basic f1c; scan SCAN-F1-COMMON "$D" GIT_DIR="$D/.git" GIT_COMMON_DIR="$D/.git"
row SCAN-F1-COMMON red-on-r15 "GIT_DIR and GIT_COMMON_DIR from the caller reach ggshield's git unchanged" val SCAN-F1-COMMON GIT_COMMON_DIR "$D/.git"
for gb in $GITS; do t=$(tag "$gb")
    SEC=FAKESECRET; e2e decoy "$gb" FAKESECRET
    row "PUSH-F1-DECOY-$t" red-on-r15 "git --git-dir=R push from inside a shallow clone of R: refused, the secret does not reach the remote (r15 pushed it)" p_refused
    e2e elsewhere "$gb" harmless
    row "PUSH-F1-ELSEWHERE-CLEAN-$t" red-on-r15 "git --git-dir=R push from an unrelated directory, clean: passes (r15 refused)" p_passed
    e2e elsewhere "$gb" FAKESECRET
    row "PUSH-F1-ELSEWHERE-SECRET-$t" green-both "the same push with a secret: refused" p_refused
    e2e wt "$gb" FAKESECRET
    row "PUSH-F1-WT-SECRET-$t" green-both "linked worktree, hooks-folder route, secret: refused" p_refused
    e2e wt "$gb" harmless
    row "PUSH-F1-WT-CLEAN-$t" green-both "linked worktree, hooks-folder route, clean: passes" p_passed
    e2e cfgwt "$gb" FAKESECRET
    row "PUSH-F1-CFGWT-SECRET-$t" green-both "linked worktree, config-hook route, secret: refused" p_refused
    e2e cfgwt "$gb" harmless
    row "PUSH-F1-CFGWT-CLEAN-$t" green-both "linked worktree, config-hook route, clean: passes" p_passed
    e2e plain "$gb" FAKESECRET
    row "PUSH-F1-PLAIN-SECRET-$t" green-both "plain repository, secret: refused" p_refused
    e2e plain "$gb" harmless
    row "PUSH-F1-PLAIN-CLEAN-$t" green-both "plain repository, clean: passes" p_passed
done
fi

# ================= F2: GIT_ATTR_SOURCE = the empty tree of the repository's own object format
if want F2; then
FMT=sha256; SEC=harmless; fx_basic f2a; SHA256_EMPTY=$(g -C "$D" hash-object -t tree --stdin </dev/null); scan SCAN-F2-CLEAN256 "$D"
# Office decision 25 Nov 2026: runcove main's judge uses the SHA-1 empty tree, so a SHA-256 repository's push is REFUSED (fails closed) until the judge's empty-tree item (runcove-t5el9) is fixed upstream; main's judge stays unmodified.
row SCAN-F2-CLEAN256 red-on-r15 "a SHA-256 repository, clean push: REFUSED by main's judge (git show fails in predicting ggshield's documents), not passed" judgerefused SCAN-F2-CLEAN256
row SCAN-F2-VALUE256 red-on-r15 "GIT_ATTR_SOURCE in ggshield's environment is the SHA-256 empty tree ($SHA256_EMPTY)" val SCAN-F2-CLEAN256 GIT_ATTR_SOURCE "$SHA256_EMPTY"
SEC=FAKESECRET; fx_basic f2b; scan SCAN-F2-SECRET256 "$D"
row SCAN-F2-SECRET256 red-on-r15 "a SHA-256 repository, secret: found and refused by the stub's scan (not by a git error)" found SCAN-F2-SECRET256
FMT=sha1; SEC=harmless; fx_basic f2c; scan SCAN-F2-CLEAN1 "$D"
row SCAN-F2-CLEAN1 green-both "a SHA-1 repository, clean: passes" cleanpass SCAN-F2-CLEAN1
row SCAN-F2-VALUE1 green-both "GIT_ATTR_SOURCE is the SHA-1 empty tree" val SCAN-F2-CLEAN1 GIT_ATTR_SOURCE "$SHA1_EMPTY"
scan SCAN-F2-CALLER "$D" GIT_ATTR_SOURCE=deadbeef
row SCAN-F2-CALLER green-both "a caller's GIT_ATTR_SOURCE is replaced by the empty tree" val SCAN-F2-CALLER GIT_ATTR_SOURCE "$SHA1_EMPTY"
# round 5 (6 Dec 2026): the scan no longer takes git from the caller's PATH, so the failing git is put in through a COPY of the hook folder whose fixed PATH lines
# (the two `PATH=...:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin; export PATH`) name the fake first; a snapshot older than round 5 has no such line and still uses the caller's PATH
cp -RP "$W/hk-test" "$W/hk-failbin" && sed "/^PATH=/s|/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin; export PATH\$|$W/failbin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin; export PATH|" "$W/hk-test/ggshield-prepush-scan" > "$W/hk-failbin/ggshield-prepush-scan" && chmod 755 "$W/hk-failbin/ggshield-prepush-scan"
HK=$W/hk-failbin scan SCAN-F2-FAILCLOSED "$D" PATH="$STUB:$W/failbin:$GITPATH"
row SCAN-F2-FAILCLOSED red-on-r15 "git hash-object failing (a fake git first on PATH): the push is refused with a message, ggshield is not reached" treerefused SCAN-F2-FAILCLOSED
SEC=FAKESECRET
for gb in $GITS; do t=$(tag "$gb"); FMT=sha256
    e2e plain "$gb" harmless
    # the judge's empty-tree item (runcove-t5el9): refused until main's judge works out the empty tree for the object format
    row "PUSH-F2-CLEAN256-$t" red-on-r15 "git push from a SHA-256 repository, clean: REFUSED by main's judge (nothing delivered)" p_judgerefused
    e2e plain "$gb" FAKESECRET
    row "PUSH-F2-SECRET256-$t" green-both "git push from a SHA-256 repository, secret: refused and not delivered (r15 refused too, but for the git error)" p_refused
    ( grep -q 'a secret:' "$T/out" ) && ok "PUSH-F2-SECRET256-WHY-$t [red-on-r15] ($V) the refusal is the scan finding the secret" || bad "PUSH-F2-SECRET256-WHY-$t [red-on-r15] ($V) the refusal is the scan finding the secret"
    FMT=sha1
done
# (round 18: the pieces helper and its two rows, PIECES-SHA1-SCRATCH and F4-PIECES-DOC, are gone with the helper; test-r18.sh covers its replacement)
fi

# ================= F3: the URL of the push must survive `git ls-remote --get-url`
if want F3; then
# the review's probe: the push goes to REAL (pushInsteadOf), ls-remote of REAL is rewritten to DECOY (insteadOf), which already holds the tip
FMT=sha1; SEC=FAKESECRET; fx_hide f3a; REAL=$W/f3a-real.git; DECOY=$W/f3a-decoy.git; g init -q --bare "$REAL"; g init -q --bare "$DECOY"
g -C "$D" push -q "$REAL" "$REM:refs/heads/main"; g -C "$D" push -q "$DECOY" main:refs/heads/anything     # real holds B, decoy holds the tip
g -C "$D" config remote.origin.url X:/repo; g -C "$D" config "url.$REAL.pushInsteadOf" X:/repo; g -C "$D" config "url.$DECOY.insteadOf" "$REAL"
URL=$REAL; scan SCAN-F3-LEAK "$D"
row SCAN-F3-LEAK red-on-r15 "url.<decoy>.insteadOf=<real> in the repo, \$2 = <real>: refused before any listing (r15: 'adds no commit the remote lacks', RC 0)" urlrefused SCAN-F3-LEAK
# the same decoy through the caller's environment (GIT_CONFIG_COUNT), which the pin removes: not a difference (the push would go to the rewritten URL too)
fx_hide f3b; g init -q --bare "$W/f3b-other.git"; g -C "$D" push -q "$W/f3b-other.git" main:refs/heads/anything
scan SCAN-F3-CALLERC "$D" GIT_CONFIG_COUNT=1 "GIT_CONFIG_KEY_0=url.$W/f3b-other.git.insteadOf" "GIT_CONFIG_VALUE_0=$URL"
row SCAN-F3-CALLERC green-both "a CALLER's -c url.<decoy>.insteadOf (removed by the pin, and already part of \$2 for the push) is not seen: the scan runs and finds S" found SCAN-F3-CALLERC
# the global config is visible under the pin: an insteadOf there that rewrites \$2 refuses
printf '[url "%s"]\n\tinsteadOf = %s\n' "$W/f3b-other.git" "$URL" > "$W/f3c.gl"
scan SCAN-F3-GLOBAL "$D" GIT_CONFIG_GLOBAL="$W/f3c.gl"
row SCAN-F3-GLOBAL red-on-r15 "an insteadOf in the GLOBAL config that rewrites \$2 is seen under the pin: refused" urlrefused SCAN-F3-GLOBAL
# the usual layout: the global insteadOf (https -> the real location) already applied by the push, so $2 is the real location and nothing rewrites it
printf '[url "%s"]\n\tinsteadOf = https://example.invalid/r.git\n' "$URL" > "$W/f3d.gl"
scan SCAN-F3-USUAL "$D" GIT_CONFIG_GLOBAL="$W/f3d.gl"
row SCAN-F3-USUAL green-both "usual layout (global insteadOf https -> real, \$2 = real, no pushInsteadOf): not refused, the scan runs and finds S" found SCAN-F3-USUAL
row SCAN-F3-GETURL-SCP green-both "git ls-remote --get-url leaves an scp-style URL alone even with the usual global https -> ssh insteadOf (behaviour of git, not of the hook)" \
    test "$(env -i PATH=$GITPATH HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null git -c url.git@github.com:.insteadOf=https://github.com/ ls-remote --get-url -- git@github.com:org/r.git)" = "git@github.com:org/r.git"
for gb in $GITS; do t=$(tag "$gb")
    # PUSH-level: the review's insteadof.sh probe, with this git
    T=$W/pushF3-$t; mkdir -p "$T"
    pg() { env -i PATH="$STUB:$(dirname "$gb"):/usr/bin:/bin" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 R15LOG="$T/log" R15KEYS=color.ui \
        "$gb" -c core.hooksPath="$W/hooks" -c user.name=t -c user.email=t@t "$@"; }
    pg init -q --bare "$T/real.git"; pg init -q --bare "$T/decoy.git"; pg init -q -b main "$T/repo"; cd "$T/repo" || exit 2
    echo base > b.txt; pg add b.txt; pg commit -qm B; pg -c core.hooksPath=/dev/null push -q "$T/real.git" main
    echo FAKESECRET > s.txt; pg add s.txt; pg commit -qm S; pg rm -q s.txt; echo clean > c.txt; pg add c.txt; pg commit -qm C
    pg -c core.hooksPath=/dev/null push -q "$T/decoy.git" main:refs/heads/anything
    pg config remote.origin.url X:/repo; pg config "url.$T/real.git.pushInsteadOf" X:/repo; pg config "url.$T/decoy.git.insteadOf" "$T/real.git"
    pg push origin main > "$T/out" 2>&1 </dev/null; RC=$?; HOOKRAN=0; grep -q '^ggshield:' "$T/out" && HOOKRAN=1
    HAS_S=$(pg --git-dir="$T/real.git" log --format=%h main -- s.txt | wc -l | tr -d ' ')
    row "PUSH-F3-LEAK-$t" red-on-r15 "the review's insteadof probe: refused, and the real remote gets no s.txt (r15 delivered it)" p_refused
    cd "$W" || exit 2
    for mode in usual callerc relative; do f3clean "$mode" "$gb"
        case $mode in
        usual) d="usual layout (global https -> real insteadOf, no pushInsteadOf), clean: passes and the commit reaches the remote" ;;
        callerc) d="a caller's git -c url.<real>.insteadOf on the push, clean: passes (the hook asks the already rewritten URL)" ;;
        relative) d="a relative-path remote (../target.git), clean: passes" ;;
        esac
        row "PUSH-F3-$(echo $mode | tr a-z A-Z)-$t" green-both "$d" p_passed
    done
done
fi

# ================= F4: stale wording
if want F4; then
row F4-SUBSHELL-1 red-on-r15 "prepush-scan no longer says GIT_NO_REPLACE_OBJECTS is exported inside _ggshield_scan's subshell" nogrep "exported inside _ggshield_scan's subshell" "$TREE/files/ggshield-prepush-scan"
row F4-SUBSHELL-2 red-on-r15 "prepush-scan no longer says the environment changes live in _ggshield_scan's own subshell (the pin is process-wide)" nogrep "environment changes for the scans (unset and set below) live in" "$TREE/files/ggshield-prepush-scan"
row F4-SUBSHELL-3 red-on-r15 "prepush-scan no longer says GIT_NO_REPLACE_OBJECTS is set per command" nogrep "set per command" "$TREE/files/ggshield-prepush-scan"
fi

guard && ok "GUARD-post ($V) real $BREW sha unchanged" || bad "GUARD-post ($V) real $BREW sha CHANGED"
echo "== $V: $pass PASS $fail FAIL"
[ "$fail" -eq 0 ]
