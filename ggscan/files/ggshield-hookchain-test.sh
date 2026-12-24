#!/bin/bash
# Test of the hookchain wrappers (20 Nov 2026, d_01M7X23WCHX9444TB7FY9BA9SF). Usage: ggshield-hookchain-test.sh [HOOKS_DIR]
# HOOKS_DIR defaults to the directory of this script; give a COPY to test a change before it goes live. Throwaway repos go
# under /tmp/qd-scratch/hookspath/run-*; no real ggshield, no key, no network: a stub ggshield treats the text FAKESECRET as
# a finding. Exits 1 if any check fails. Poka-yoke: case 1 fails if a hook name in `git help hooks` has no wrapper here.
HK=${1:-$(cd "$(dirname "$0")" && pwd -P)}
HK=$(cd "$HK" && pwd -P) || exit 2
# round 26: the rows set their own GIT_CONFIG_COUNT/KEY_0/VALUE_0, so the caller's forced entries (an ordinary shell here exports KEY_1..4) must not leak in
# (an unset, not an `env -i` re-exec: install.sh passes ZSHENV_GUARD through to this script, and a re-exec with a clean environment would drop it, so the guard rows would be skipped)
# Global and system git config need no unset: the export of GIT_CONFIG_GLOBAL and GIT_CONFIG_NOSYSTEM=1 below runs before any row, and every later row sets its own.
for _v in $(env | grep -oE '^GIT_CONFIG_(COUNT|PARAMETERS|KEY_[0-9]+|VALUE_[0-9]+)='); do unset "${_v%=}"; done
unset _v
ROOT=/tmp/qd-scratch/hookspath/run-$$-$(date +%H%M%S)
mkdir -p "$ROOT/bin" || exit 2
FAILS=0
export SCANLOG=$ROOT/scans.log
ok() { printf 'PASS %s\n' "$1"; }
bad() { printf 'FAIL %s%s\n' "$1" "${2:+ -- $2}"; FAILS=$((FAILS+1)); }
eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected [$2] got [$3]"; fi; }

# stub ggshield: `secret scan pre-commit` fails on a staged FAKESECRET; `secret scan commit-range` has the real JSON shape.
cat > "$ROOT/bin/ggshield" <<'PYEOF'
#!/usr/bin/env python3
import sys, subprocess, json, re
a = sys.argv[1:]
if a[:1] == ["--version"]: print("ggshield, version 1.57.0"); sys.exit(0)
if "pre-commit" in a:
    d = subprocess.run(["git", "diff", "--cached"], capture_output=True, text=True).stdout
    sys.exit(1 if "FAKESECRET" in d else 0)
import os
open(os.environ.get("SCANLOG", "/dev/null"), "a").write("scan\n")
rng = a[-1].split()
commits = subprocess.run(["git", "rev-list", *rng, "--"], capture_output=True, text=True, check=True).stdout.split()
scans, tot = [], 0
for c in commits:
    p = subprocess.run(["git", "show", c, "--patch", "--no-color", "--format="], capture_output=True, text=True).stdout
    n = 1 if "FAKESECRET" in p else 0
    ents = []   # r20: one entry per document, clean files too (main's judge compares them by name)
    for ch in re.split(r"(?m)^diff --git ", p)[1:]:
        m = re.search(r"(?m)^\+\+\+ b/(.*)$", ch) or re.search(r"(?m)^--- a/(.*)$", ch)
        hit = bool(m and "FAKESECRET" in ch[m.end():])
        if m: ents.append({"filename": m.group(1).rstrip("\t"), "total_incidents": int(hit), "incidents": [{"type": "Fake"}] if hit else []})
    tot += n
    scans.append({"type": "commit", "id": c, "total_incidents": n,
                  "entities_with_incidents": ents})
print(json.dumps({"type": "commit-range", "total_incidents": tot, "scans": scans}))
sys.exit(1 if tot else 0)
PYEOF
chmod +x "$ROOT/bin/ggshield"
# round 3 (6 Dec 2026, security's ruling): the scan takes ggshield and python3 from fixed folders and has NO override. This suite runs a TEST COPY of
# the folder under test, whose scan has its one tool-folder line rewritten to name the stub's folder first; everything below (HK) is that copy.
# Row TC1 shows the copy differs from the folder under test in that line only. The folder under test itself is never run with a stub.
HK_SRC=$HK; HK=$ROOT/hk
PRODLINE='_ggshield_gg=$(_ggshield_find ggshield /usr/local/bin); _ggshield_py=$(_ggshield_find python3 /usr/local/bin); _ggshield_test_env='
TESTLINE="_ggshield_gg=\$(_ggshield_find ggshield $ROOT/bin:/usr/local/bin:/usr/bin); _ggshield_py=\$(_ggshield_find python3 $ROOT/bin:/usr/local/bin:/usr/bin); _ggshield_test_env='SCANLOG R15LOG R15KEYS R15PATHSPEC STUBVER STUBREASON STUBEXTRA STUBDROPENT STUBERR STUBDROP'"
cp -RP "$HK_SRC" "$HK" || exit 2
nprod=0
while IFS= read -r l || [ -n "$l" ]; do
    if [ "$l" = "$PRODLINE" ]; then printf '%s\n' "$TESTLINE"; nprod=$((nprod+1)); else printf '%s\n' "$l"; fi
done < "$HK_SRC/ggshield-prepush-scan" > "$ROOT/scan.rendered" || exit 2
[ "$nprod" -eq 1 ] || { echo "the scan has $nprod tool-folder lines, expected exactly 1" >&2; exit 2; }
cat "$ROOT/scan.rendered" > "$HK/ggshield-prepush-scan"
# round 7: the scan is the git config hook hook.ggscan (as in ~/.gitconfig); the forced folder's pre-push only chains
HOOKCFG=$(printf '[hook "ggscan"]\n\tevent = pre-push\n\tcommand = %s/ggshield-prepush-scan\n' "$HK")
printf '%s\n' "$HOOKCFG" > "$ROOT/gitconfig-global"
export PATH="$ROOT/bin:$PATH" GIT_TERMINAL_PROMPT=0 GIT_CONFIG_GLOBAL="$ROOT/gitconfig-global" GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
forced() { export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="$HK"; }
unforced() { unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0; }
forced
SEC='token=FAKESECRET_0a1b2c3d4e5f60718293a4b5c6d7e8f9'

# ---- 1. every hook name git documents has a wrapper here
NAMES=$(GIT_PAGER=cat MANPAGER=cat git help hooks 2>/dev/null | col -b | grep -E '^   [a-z0-9-]+$' | tr -d ' ' | sort -u)
n=$(printf '%s\n' "$NAMES" | wc -l | tr -d ' ')
if [ "$n" -ge 25 ]; then ok "1 git help hooks lists $n names"; else bad "1 git help hooks lists $n names (parse broke?)"; fi
missing=
for h in $NAMES; do [ -f "$HK/$h" ] && [ -x "$HK/$h" ] || missing="$missing $h"; done
if [ -z "$missing" ]; then ok "1 every hook name has an executable wrapper"; else bad "1 hook names with no wrapper" "$missing"; fi
if [ -f "$HK/ggshield-hookchain.sh" ]; then ok "1 library present"; else bad "1 library missing"; fi
# TC1 (round 3): the test copy is the folder under test with that ONE line of the scan rewritten and nothing else changed (names, modes, symlinks, bytes)
# Round 33: ggshield-staged-scan is a symlink to the scan and diff -r follows it, so the one line shows twice (4 changed lines), and the link's target is compared as well.
tcdiff=$(diff -r "$HK_SRC" "$HK" 2>&1 | grep -c '^[<>]'); tcls=$(cd "$HK_SRC" && find . | LC_ALL=C sort | tr '\n' ' ')
if [ "$tcdiff" -eq 4 ] && [ "$(readlink "$HK_SRC/ggshield-staged-scan")" = "$(readlink "$HK/ggshield-staged-scan")" ] && [ "$(readlink "$HK/ggshield-staged-scan")" = ggshield-prepush-scan ] && [ "$tcls" = "$(cd "$HK" && find . | LC_ALL=C sort | tr '\n' ' ')" ] && diff -r "$HK_SRC" "$HK" 2>&1 | grep -q '^diff -r .*ggshield-prepush-scan'; then ok "TC1 the test copy differs from the folder under test in the scan's one tool-folder line only"; else bad "TC1 the test copy differs from the folder under test by more than the scan's one line" "$(diff -r "$HK_SRC" "$HK" 2>&1 | head -6 | tr '\n' '|')"; fi
if ! grep -v '^[[:space:]]*#' "$HK_SRC/ggshield-prepush-scan" | grep -q 'GGSHIELD_TOOL_DIRS'; then ok "TC2 the folder under test has no tool-folder override variable"; else bad "TC2 the folder under test reads GGSHIELD_TOOL_DIRS"; fi

mkrepo() { # NAME -> sets W (worktree) and bare remote W.git
    W=$ROOT/$1; mkdir -p "$W"; git init -q --bare "$W.git"; git init -q -b main "$W"; cd "$W" || exit 2
    git config commit.gpgsign false; git remote add origin "$W.git"
    echo base > base.txt; git add .; git commit -qm base; git push -q origin main </dev/null
}
# rec FILE LOGFILE [EXIT]: a repo hook that logs "name|args|stdin=<stdin with newlines as ~>" and exits EXIT
rec() { printf '#!/bin/sh\nprintf "%%s|%%s|stdin=%%s\\n" "$(basename "$0")" "$*" "$(cat 2>/dev/null | tr "\\n" "~")" >> "%s"\nexit %s\n' "$2" "${3:-0}" > "$1"; chmod +x "$1"; }
pushed() { if [ "$(git rev-parse main)" = "$(git --git-dir="$W.git" rev-parse main 2>/dev/null)" ]; then echo yes; else echo no; fi; }
cm() { echo "$1" > "$2"; git add -A; git commit -q -m "$1" </dev/null; }
cms() { echo "$1" > "$2"; git add -A; git commit -q --no-verify -m secret </dev/null; } # a secret must get past the commit scan to test the push scan

# ---- 2. plain repo, hooks in .git/hooks (lefthook / hand-written style)
mkrepo plain; L=$ROOT/plain.log
rec .git/hooks/pre-commit "$L"; rec .git/hooks/commit-msg "$L"; rec .git/hooks/post-commit "$L"; rec .git/hooks/post-checkout "$L"
echo a > a.txt; git add a.txt; git commit -q -m one </dev/null; rc=$?
eq "2 plain: commit rc" 0 $rc
eq "2 plain: pre-commit, commit-msg, post-commit ran in order" "pre-commit commit-msg post-commit" "$(cut -d'|' -f1 "$L" | tr '\n' ' ' | sed 's/ $//')"
eq "2 plain: commit-msg got the message file argument" ".git/COMMIT_EDITMSG" "$(grep '^commit-msg' "$L" | cut -d'|' -f2)"
: > "$L"; git checkout -q -b side </dev/null; git checkout -q main </dev/null 2>/dev/null; if grep -q '^post-checkout|' "$L"; then ok "2 plain: post-checkout ran (was dropped before)"; else bad "2 plain: post-checkout did not run"; fi
rec .git/hooks/pre-commit "$ROOT/x.log" 7; echo b > b.txt; git add b.txt; git commit -q -m two </dev/null; rc=$?
eq "2 plain: failing pre-commit refuses the commit" 1 $rc
rec .git/hooks/pre-commit "$ROOT/x.log" 0
printf '#!/bin/sh\nexit 7\n' > .git/hooks/commit-msg; git commit -q -m two </dev/null; rc=$?
eq "2 plain: failing commit-msg refuses the commit" 1 $rc
rm -f .git/hooks/commit-msg
printf '#!/bin/sh\ncat > "%s"\nexit 7\n' "$ROOT/stdin.out" > .git/hooks/post-rewrite; chmod +x .git/hooks/post-rewrite
printf 'x y\n' | "$HK/post-rewrite" amend; rc=$?
eq "2 wrapper passes exit code 7" 7 $rc; eq "2 wrapper passes stdin" "x y" "$(cat "$ROOT/stdin.out")"
printf '#!/bin/sh\ncat > "%s"\n' "$ROOT/rw.out" > .git/hooks/post-rewrite
git commit -q --amend -m amended </dev/null
if [ "$(awk '{print $2}' "$ROOT/rw.out" | head -1)" = "$(git rev-parse HEAD)" ]; then ok "2 post-rewrite stdin (old new) through git commit --amend"; else bad "2 post-rewrite stdin" "$(cat "$ROOT/rw.out" 2>&1)"; fi
rm -f .git/hooks/post-rewrite
printf '#!/bin/sh\nexit 9\n' > .git/hooks/pre-commit; chmod -x .git/hooks/pre-commit; echo c > c.txt; git add c.txt; git commit -q -m three </dev/null 2>/dev/null; eq "2 non-executable repo hook is skipped as git skips it" 0 $?
printf '#!/bin/sh\nexit 0\n' > .git/hooks/pre-commit; chmod +x .git/hooks/pre-commit
rec .git/hooks/pre-push "$ROOT/pp.log"; : > "$ROOT/pp.log"
git push -q origin main </dev/null 2>/dev/null; rc=$?
eq "2 plain: clean push rc" 0 $rc; eq "2 plain: clean push landed" yes "$(pushed)"
if grep -q '^pre-push|origin [^|]*|stdin=refs/heads/main [0-9a-f]\{40\} refs/heads/main [0-9a-f]\{40\}~$' "$ROOT/pp.log"; then ok "2 plain: repo pre-push got remote args and the ref line on stdin"; else bad "2 plain: repo pre-push args/stdin" "$(cat "$ROOT/pp.log")"; fi
: > "$ROOT/pp.log"; cms "$SEC" s.env; git push -q origin main </dev/null 2>/dev/null; rc=$?
eq "2 plain: secret push refused rc" 1 $rc; eq "2 plain: secret push not landed" no "$(pushed)"; if [ -s "$ROOT/pp.log" ]; then ok "2 plain (r7): repo pre-push still runs after a refused scan (git runs config hook first, does not stop the folder hook)"; else bad "2 plain (r7): repo pre-push expected to run"; fi
git reset -q --hard HEAD~1

# ---- 3. repo with no hooks at all
mkrepo nohooks
cm one a.txt; git checkout -q -b x </dev/null; git checkout -q main </dev/null; git merge -q x </dev/null >/dev/null 2>&1; git update-ref refs/tags/t HEAD </dev/null; eq "3 nohooks: commit/checkout/merge/update-ref" 0 $?
git push -q origin main </dev/null 2>/dev/null; eq "3 nohooks: clean push rc" 0 $?
cms "$SEC" s.env; git push -q origin main </dev/null 2>/dev/null; eq "3 nohooks: secret push rc" 1 $?; eq "3 nohooks: secret push not landed" no "$(pushed)"
git reset -q --hard HEAD~1
echo "$SEC" > s2.env; git add s2.env; git commit -q -m s </dev/null 2>/dev/null; eq "3 nohooks: pre-commit scan still refuses a staged secret" 1 $?; git reset -q --hard HEAD

# ---- 4. husky v9 style (core.hooksPath=.husky/_)
mkrepo husky9; L=$ROOT/h9.log
mkdir -p .husky/_; cat > .husky/_/h <<'EOS'
#!/usr/bin/env sh
[ "$HUSKY" = "2" ] && set -x
n=$(basename "$0")
s=$(dirname "$(dirname "$0")")/$n
[ ! -f "$s" ] && exit 0
export PATH="node_modules/.bin:$PATH"
sh -e "$s" "$@"
c=$?
[ $c != 0 ] && echo "husky - $n script failed (code $c)"
exit $c
EOS
for n in pre-commit pre-push commit-msg post-commit; do printf '#!/usr/bin/env sh\n. "$(dirname "$0")/h"\n' > .husky/_/$n; chmod +x .husky/_/$n; done
printf 'echo "husky-pre-commit sees count=[${GIT_CONFIG_COUNT-unset}] hp=[$(git config core.hooksPath)]" >> "%s"\n' "$L" > .husky/pre-commit
printf 'cat >> "%s"; echo "husky-pre-push $*" >> "%s"\n' "$L" "$L" > .husky/pre-push
printf 'echo "husky-commit-msg $1" >> "%s"\n' "$L" > .husky/commit-msg
git add -A; git commit -q --no-verify -m husky-files </dev/null; git push -q origin main </dev/null 2>/dev/null
git config core.hooksPath .husky/_
unforced; cms "$SEC" s0.env; git push -q origin main </dev/null 2>/dev/null; eq "4 husky control (no forced env) (r7): secret push is refused by the config hook (was the gap)" no "$(pushed)"; git reset -q --hard HEAD~1; git push -q -f origin main </dev/null 2>/dev/null; forced
: > "$L"; echo a > a.txt; git add a.txt; git commit -q -m one </dev/null; rc=$?
eq "4 husky: commit rc" 0 $rc
if grep -q 'husky-pre-commit sees count=\[unset\] hp=\[.husky/_\]' "$L"; then ok "4 husky: pre-commit ran, repo hook sees no forced env and its own hooksPath"; else bad "4 husky: pre-commit" "$(cat "$L")"; fi
if grep -q '^husky-commit-msg ' "$L"; then ok "4 husky: commit-msg ran"; else bad "4 husky: commit-msg"; fi
eq "4 husky: core.hooksPath under forced env shows the hooks dir" "$HK" "$(git config core.hooksPath)"
eq "4 husky: --local still shows the repo's" ".husky/_" "$(git config --local core.hooksPath)"
: > "$L"; git push -q origin main </dev/null 2>/dev/null; rc=$?
eq "4 husky: clean push rc" 0 $rc; eq "4 husky: clean push landed" yes "$(pushed)"
if grep -q '^husky-pre-push origin ' "$L"; then ok "4 husky: pre-push ran after the scan with the remote args"; else bad "4 husky: pre-push" "$(cat "$L")"; fi
if grep -q 'refs/heads/main ' "$L"; then ok "4 husky: pre-push got the ref lines"; else bad "4 husky: pre-push stdin"; fi
: > "$L"; cms "$SEC" s.env; git push -q origin main </dev/null 2>/dev/null; rc=$?
eq "4 husky: secret push refused rc" 1 $rc; eq "4 husky: secret push not landed" no "$(pushed)"; eq "4 husky (r7): husky pre-push still runs after a refused scan (the push is refused anyway)" 1 "$(grep -c '^husky-pre-push' "$L")"
git reset -q --hard HEAD~1
echo "$SEC" > s3.env; git add s3.env; git commit -q -m s </dev/null 2>/dev/null; eq "4 husky: staged secret refused at commit" 1 $?; git reset -q --hard HEAD

# ---- 5. husky v8 style (core.hooksPath=.husky, hooks source _/husky.sh)
mkrepo husky8; L=$ROOT/h8.log; mkdir -p .husky/_
printf '#!/usr/bin/env sh\nif [ -z "$husky_skip_init" ]; then\n  husky_skip_init=1; export husky_skip_init\n  sh -e "$0" "$@"; exit $?\nfi\n' > .husky/_/husky.sh
printf '#!/usr/bin/env sh\n. "$(dirname -- "$0")/_/husky.sh"\necho "v8-pre-commit" >> "%s"\n' "$L" > .husky/pre-commit; chmod +x .husky/pre-commit
git config core.hooksPath .husky; echo a > a.txt; git add a.txt; git commit -q -m one </dev/null; eq "5 husky8: commit rc" 0 $?
if grep -q v8-pre-commit "$L"; then ok "5 husky8: hook ran"; else bad "5 husky8: hook"; fi

# ---- 6. relative and absolute local hooksPath, from a subdirectory
mkrepo relpath; L=$ROOT/rel.log; mkdir -p .githooks sub; rec .githooks/pre-commit "$L"; git config core.hooksPath .githooks
cd sub; echo a > a.txt; git add a.txt; git commit -q -m one </dev/null; eq "6 relative hooksPath, commit from a subdirectory" 1 "$(grep -c '^pre-commit' "$L")"; cd "$W"
git config core.hooksPath "$W/.githooks"; : > "$L"; cm two b.txt; eq "6 absolute hooksPath" 1 "$(grep -c '^pre-commit' "$L")"
mkdir -p "$ROOT/homehooks"; rec "$ROOT/homehooks/pre-commit" "$L"; git config core.hooksPath "$ROOT/homehooks"; : > "$L"; cm three c.txt; eq "6 hooksPath outside the repo" 1 "$(grep -c '^pre-commit' "$L")"
git config core.hooksPath "$HK"; cm four d.txt; eq "6 hooksPath = the hooks dir itself: no recursion, commit ok" 0 $?
git config --unset core.hooksPath
printf '[core]\n\thooksPath = %s/homehooks\n' "$ROOT" > "$ROOT/gg2"; mkdir -p .git/hooks; rec .git/hooks/pre-commit "$L"; : > "$L"
GIT_CONFIG_GLOBAL="$ROOT/gg2" cm five e.txt; eq "6 a global hooksPath is not taken for the repo's own" 1 "$(grep -c '^pre-commit' "$L")"

# an include in the repo's config that sets hooksPath is followed (fast path must not skip it)
printf '[core]\n\thooksPath = %s/homehooks\n' "$ROOT" > "$ROOT/inc.cfg"; git config include.path "$ROOT/inc.cfg"; : > "$L"; cm six f.txt; eq "6 hooksPath set through an include is followed" 1 "$(grep -c '^pre-commit' "$L")"
git config --unset include.path

# ---- 7. linked worktree: hooks of the main repo; worktree-config hooksPath
mkrepo wt; L=$ROOT/wt.log; rec .git/hooks/pre-commit "$L"; rec .git/hooks/post-checkout "$L"
git worktree add -q "$ROOT/wt2" -b wtb </dev/null 2>/dev/null; : > "$L"; ( cd "$ROOT/wt2" && echo w > w.txt && git add w.txt && git commit -q -m w </dev/null ); eq "7 worktree: main repo's .git/hooks/pre-commit ran" 1 "$(grep -c '^pre-commit' "$L")"
git config extensions.worktreeConfig true; mkdir -p "$ROOT/wthooks"; rec "$ROOT/wthooks/pre-commit" "$ROOT/wt-own.log"
( cd "$ROOT/wt2" && git config --worktree core.hooksPath "$ROOT/wthooks" && echo w2 > w2.txt && git add w2.txt && git commit -q -m w2 </dev/null )
eq "7 worktree: its own worktree-config hooksPath ran" 1 "$(grep -c '^pre-commit' "$ROOT/wt-own.log")"
: > "$L"; cm m1 m.txt; eq "7 main checkout still uses .git/hooks" 1 "$(grep -c '^pre-commit' "$L")"
( cd "$ROOT/wt2" && echo "$SEC" > s.env && git add s.env && git commit -q -m sec --no-verify </dev/null && git push -q origin wtb </dev/null 2>/dev/null ); rc=$?
eq "7 worktree: secret push refused" 1 $rc
if [ -z "$(git --git-dir="$W.git" rev-parse -q --verify refs/heads/wtb)" ]; then ok "7 worktree: branch not on the remote"; else bad "7 worktree: branch landed"; fi

# ---- 8. bare remote with its own hooks (receiving side)
mkrepo recv; printf '#!/bin/sh\ncat > "%s"\nexit 0\n' "$ROOT/pre-receive.in" > "$W.git/hooks/pre-receive"; chmod +x "$W.git/hooks/pre-receive"
printf '#!/bin/sh\necho "$1" >> "%s"\nexit 1\n' "$ROOT/update.log" > "$W.git/hooks/update"; chmod +x "$W.git/hooks/update"
cm one a.txt; git push -q origin main </dev/null 2>/dev/null; rc=$?
eq "8 bare remote: its update hook (exit 1) rejects the push" 1 $rc; eq "8 bare remote: update hook got the ref name" refs/heads/main "$(head -1 "$ROOT/update.log")"
if [ -s "$ROOT/pre-receive.in" ]; then ok "8 bare remote: pre-receive got stdin"; else bad "8 bare remote: pre-receive stdin"; fi
rm -f "$W.git/hooks/update"; git push -q origin main </dev/null 2>/dev/null; eq "8 bare remote: push passes once update is gone" 0 $?

# ---- 9. reference-transaction and post-index-change (hot hooks): arguments and stdin; fine when absent
mkrepo hot; L=$ROOT/hot.log; rec .git/hooks/reference-transaction "$L"; : > "$L"; cm one a.txt
if grep -q '^reference-transaction|prepared|stdin=' "$L" && grep -q '^reference-transaction|committed|' "$L"; then ok "9 reference-transaction: prepared and committed with stdin"; else bad "9 reference-transaction" "$(cat "$L")"; fi
rm -f .git/hooks/reference-transaction; cm two b.txt; eq "9 no reference-transaction hook: ok" 0 $?
rec .git/hooks/post-index-change "$L"; : > "$L"; echo z > z.txt; git add z.txt; if [ -s "$L" ]; then ok "9 post-index-change ran"; else bad "9 post-index-change"; fi

# ---- 10. push-to-checkout: no repo hook -> git's own default update (updateInstead) still works
mkrepo ptc; git clone -q -b main "$W.git" "$ROOT/ptc-target" 2>/dev/null; ( cd "$ROOT/ptc-target" && git config receive.denyCurrentBranch updateInstead )
cm one a.txt; git remote add t "$ROOT/ptc-target"; git push -q t main:main </dev/null 2>/dev/null; rc=$?
eq "10 updateInstead push rc" 0 $rc; eq "10 updateInstead: the target worktree has the file" "one" "$(cat "$ROOT/ptc-target/a.txt" 2>/dev/null)"
( cd "$ROOT/ptc-target" && echo dirty >> a.txt ); cm two a.txt; git push -q t main:main </dev/null 2>/dev/null; eq "10 updateInstead: dirty target refused (as git does)" 1 $?
( cd "$ROOT/ptc-target" && git checkout -q a.txt )
printf '#!/bin/sh\necho "$1" >> "%s"\ngit read-tree -u -m HEAD "$1"\n' "$ROOT/ptc.log" > "$ROOT/ptc-target/.git/hooks/push-to-checkout"; chmod +x "$ROOT/ptc-target/.git/hooks/push-to-checkout"
git push -q t main:main </dev/null 2>/dev/null; eq "10 repo's own push-to-checkout runs instead" "$(git rev-parse HEAD)" "$(head -1 "$ROOT/ptc.log" 2>/dev/null)"

# ---- 11. environment handed to the repo's hook; only OUR forced variables are removed
mkrepo envr; printf '#!/bin/sh\necho "count=[${GIT_CONFIG_COUNT-unset}] k=[${GIT_CONFIG_KEY_0-unset}]" > "%s"\n' "$ROOT/env.out" > .git/hooks/post-merge; chmod +x .git/hooks/post-merge
"$HK/post-merge" 0; eq "11 forced vars removed for the repo's hook" "count=[unset] k=[unset]" "$(cat "$ROOT/env.out")"
GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_1=user.name GIT_CONFIG_VALUE_1=zz "$HK/post-merge" 0; eq "11 our entry at 0 with a foreign one at 1: ours removed, the foreign one re-packed to 0" "count=[1] k=[user.name]" "$(cat "$ROOT/env.out")"
GIT_CONFIG_VALUE_0="$ROOT" "$HK/post-merge" 0; eq "11 another tool's hooksPath value is left alone" "count=[1] k=[core.hooksPath]" "$(cat "$ROOT/env.out")"
# round 6: ~/.zshenv APPENDS our entry after a parent's own GIT_CONFIG_*, so ours can sit at any index. Only ours is removed.
cat > .git/hooks/post-merge <<'EOS'
#!/bin/sh
o="count=[${GIT_CONFIG_COUNT-unset}]"
for i in 0 1 2 3; do eval "o=\"\$o k$i=[\${GIT_CONFIG_KEY_$i-unset}] v$i=[\${GIT_CONFIG_VALUE_$i-unset}]\""; done
echo "$o" > "$ENV_OUT"
EOS
chmod +x .git/hooks/post-merge; export ENV_OUT="$ROOT/env2.out"; : > "$ENV_OUT"
U='k0=[unset] v0=[unset] k1=[unset] v1=[unset] k2=[unset] v2=[unset] k3=[unset] v3=[unset]'
eq "11 ours alone at 0: all removed" "count=[unset] $U" "$(env -u GIT_CONFIG_COUNT GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="$HK" "$HK/post-merge" 0; cat "$ROOT/env2.out")"
eq "11 foreign at 0, ours appended at 1: ours removed, foreign kept in place" "count=[1] k0=[foo.bar] v0=[x y] k1=[unset] v1=[unset] k2=[unset] v2=[unset] k3=[unset] v3=[unset]" \
    "$(GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=foo.bar GIT_CONFIG_VALUE_0='x y' GIT_CONFIG_KEY_1=core.hooksPath GIT_CONFIG_VALUE_1="$HK" "$HK/post-merge" 0; cat "$ROOT/env2.out")"
eq "11 ours in the middle of three: the others close up in order" "count=[2] k0=[a.b] v0=[1] k1=[c.d] v1=[2] k2=[unset] v2=[unset] k3=[unset] v3=[unset]" \
    "$(GIT_CONFIG_COUNT=3 GIT_CONFIG_KEY_0=a.b GIT_CONFIG_VALUE_0=1 GIT_CONFIG_KEY_1=core.hooksPath GIT_CONFIG_VALUE_1="$HK" GIT_CONFIG_KEY_2=c.d GIT_CONFIG_VALUE_2=2 "$HK/post-merge" 0; cat "$ROOT/env2.out")"
eq "11 a foreign core.hooksPath (another folder) at 0 is kept, ours at 1 removed" "count=[1] k0=[core.hooksPath] v0=[$ROOT] k1=[unset] v1=[unset] k2=[unset] v2=[unset] k3=[unset] v3=[unset]" \
    "$(GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="$ROOT" GIT_CONFIG_KEY_1=core.hooksPath GIT_CONFIG_VALUE_1="$HK" "$HK/post-merge" 0; cat "$ROOT/env2.out")"
eq "11 no entry of ours (foreign only): nothing changes" "count=[2] k0=[a.b] v0=[1] k1=[c.d] v1=[2] k2=[unset] v2=[unset] k3=[unset] v3=[unset]" \
    "$(GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=a.b GIT_CONFIG_VALUE_0=1 GIT_CONFIG_KEY_1=c.d GIT_CONFIG_VALUE_1=2 "$HK/post-merge" 0; cat "$ROOT/env2.out")"
eq "11 two entries of ours (duplicate): both removed, foreign kept" "count=[1] k0=[a.b] v0=[1] k1=[unset] v1=[unset] k2=[unset] v2=[unset] k3=[unset] v3=[unset]" \
    "$(GIT_CONFIG_COUNT=3 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="$HK" GIT_CONFIG_KEY_1=a.b GIT_CONFIG_VALUE_1=1 GIT_CONFIG_KEY_2=core.hooksPath GIT_CONFIG_VALUE_2="$HK" "$HK/post-merge" 0; cat "$ROOT/env2.out")"
eq "11 a non-numeric count is left alone (unforce called directly: git itself dies on such a count)" "count=[x] k0=[core.hooksPath]" \
    "$(GIT_CONFIG_COUNT=x GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="$HK" sh -c '. "$1/ggshield-hookchain.sh"; _gh_unforce; echo "count=[$GIT_CONFIG_COUNT] k0=[$GIT_CONFIG_KEY_0]"' "$HK/x" "$HK")"
# end to end: the repo's husky-style hooksPath is honoured when our entry is appended after a foreign one, and git still sees the foreign setting
mkrepo appended; L=$ROOT/app.log; mkdir -p .githooks; printf '#!/bin/sh\necho "repo-pre-commit count=[$GIT_CONFIG_COUNT] k0=[$GIT_CONFIG_KEY_0] hp=[$(git config core.hooksPath)]" >> "%s"\n' "$L" > .githooks/pre-commit; chmod +x .githooks/pre-commit
git config core.hooksPath .githooks; export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=foo.bar GIT_CONFIG_VALUE_0=x GIT_CONFIG_KEY_1=core.hooksPath GIT_CONFIG_VALUE_1="$HK"
echo a > a.txt; git add a.txt; git commit -q -m one </dev/null; eq "11 appended entry: commit rc" 0 $?
eq "11 appended entry: the repo's own pre-commit ran and saw only the foreign entry" "repo-pre-commit count=[1] k0=[foo.bar] hp=[.githooks]" "$(cat "$L")"
forced

# ---- 12. lefthook-managed style: the repo's own pre-push in .git/hooks, no local hooksPath; forced env and global-config routes
mkrepo lh; L=$ROOT/lh.log; printf '#!/bin/sh\necho "lefthook-style $1" >> "%s"\n' "$L" > .git/hooks/pre-push; chmod +x .git/hooks/pre-push
cm one a.txt; git push -q origin main </dev/null 2>/dev/null; eq "12 lefthook-style pre-push ran (forced env)" 1 "$(grep -c '^lefthook-style' "$L")"
unforced; printf '[core]\n\thooksPath = %s\n%s\n' "$HK" "$HOOKCFG" > "$ROOT/gg3"; : > "$L"; cm two b.txt; GIT_CONFIG_GLOBAL="$ROOT/gg3" git push -q origin main </dev/null 2>/dev/null; eq "12 same via the global config (no forced env)" 1 "$(grep -c '^lefthook-style' "$L")"; forced


# ---- 14. round 7: the scan runs ONCE per push, from the git config hook; the folder's pre-push only chains. Never twice, never none.
nscans() { grep -c '^scan$' "$SCANLOG" 2>/dev/null || true; }
RZ=$ROOT/zd; mkdir -p "$RZ"
# a clean push in a repo with the given setup: expect exactly one scan, the repo hook (husky or plain) once, the push landed
r7row() { # LABEL  (repo already made, one clean commit ready)  EXPECT_REPO_HOOK_LOG
    : > "$SCANLOG"; : > "$L"; git push -q origin main </dev/null 2>/dev/null; rc=$?
    eq "14 $1: clean push rc" 0 $rc; eq "14 $1: clean push landed" yes "$(pushed)"
    eq "14 $1: scanned exactly once" 1 "$(nscans)"
    eq "14 $1: repo pre-push ran exactly once" 1 "$(grep -c "$2" "$L")"
}
r7secret() { # LABEL: a secret push must be refused and scanned exactly once
    : > "$SCANLOG"; git push -q origin main </dev/null 2>/dev/null; rc=$?
    eq "14 $1: secret push refused rc" 1 $rc; eq "14 $1: secret push not landed" no "$(pushed)"; eq "14 $1: secret scanned exactly once" 1 "$(nscans)"
    git reset -q --hard HEAD~1
}
# plain repo (hooks in .git/hooks), forced env + config hook
mkrepo r7plain; L=$ROOT/r7plain.log; printf '#!/bin/sh\necho "plain-pre-push $1" >> "%s"\n' "$L" > .git/hooks/pre-push; chmod +x .git/hooks/pre-push
cm one a.txt; r7row "plain, forced env" '^plain-pre-push'
cms "$SEC" s.env; r7secret "plain, forced env"
# husky style (own core.hooksPath), forced env
mkrepo r7husky; L=$ROOT/r7husky.log; mkdir -p .husky/_; printf '#!/usr/bin/env sh\n. "$(dirname "$0")/h"\n' > .husky/_/pre-push; chmod +x .husky/_/pre-push
printf 'n=$(basename "$0")\ns=$(dirname "$(dirname "$0")")/$n\n[ ! -f "$s" ] && exit 0\nsh -e "$s" "$@"\n' > .husky/_/h
printf 'cat > /dev/null; echo "husky-pre-push $1" >> "%s"\n' "$L" > .husky/pre-push
git add -A; git commit -q --no-verify -m husky-files </dev/null; git push -q origin main </dev/null 2>/dev/null; git config core.hooksPath .husky/_
cm one a.txt; r7row "husky, forced env" '^husky-pre-push'
cms "$SEC" s.env; r7secret "husky, forced env"
# husky, NO forced env (IDE / GUI tool / env -i): only the config hook scans, husky's own hook still runs once
unforced
cm two b.txt; r7row "husky, no forced env" '^husky-pre-push'
cms "$SEC" s2.env; r7secret "husky, no forced env"
# no forced env and no global hooksPath at all (only the config hook in the global config): the scan still runs once
mkrepo r7bare; L=$ROOT/r7bare.log; : > "$L"; cm one a.txt; : > "$SCANLOG"; git push -q origin main </dev/null 2>/dev/null; eq "14 no env, plain repo: clean push landed" yes "$(pushed)"; eq "14 no env, plain repo: scanned exactly once" 1 "$(nscans)"
cms "$SEC" s.env; r7secret "no env, plain repo"
forced
# KEY_i scrubbed (quarterdeck's launcher drops names containing KEY): COUNT and VALUE_0 remain, KEY_0 is gone. Git itself refuses
# every command (fail closed: nothing is pushed, nothing is skipped); the ~/.zshenv guard of a new zsh repairs it, then one scan.
mkrepo r7scrub; L=$ROOT/r7scrub.log; : > "$L"; cm one a.txt; cms "$SEC" s.env
unset GIT_CONFIG_KEY_0; export GIT_CONFIG_COUNT=1 GIT_CONFIG_VALUE_0="$HK"
: > "$SCANLOG"; git push -q origin main </dev/null 2>/dev/null; rc=$?
if [ "$rc" -ne 0 ]; then ok "14 scrubbed KEY_0: git refuses the push (rc $rc)"; else bad "14 scrubbed KEY_0: push did not fail"; fi
eq "14 scrubbed KEY_0: secret not landed" no "$(unset GIT_CONFIG_COUNT GIT_CONFIG_VALUE_0; pushed)"
if [ -n "${ZSHENV_GUARD:-}" ] && [ -f "$ZSHENV_GUARD" ]; then
    # round 3: the guard names the folder under test (install.sh pointed its _ggh line at it); the rows below push through the TEST COPY, so the copy points at that
    sed -e "s|^_ggh=.*|_ggh=\"$HK\"|" -e "s|^_ggr=.*|_ggr=\"$HK\"|" -e "s|^_ggp=.*|_ggp=\"$HK/ggshield-prepush-scan\"|" "$ZSHENV_GUARD" > "$RZ/.zshenv"
    # T14 (10 Dec 2026): the guard under test must set its own folder and scan path (an extraction that drops _ggr/_ggu sent every push to hook.noscanner)
    gdef=defined; for v in _ggr _ggu; do grep -q "\$$v" "$ZSHENV_GUARD" && ! grep -q "^$v=" "$ZSHENV_GUARD" && gdef="$v used but never set"; done
    eq "14 zshenv guard: every folder variable the extracted guard reads (_ggr, _ggu) is set in it" defined "$gdef"
    : > "$SCANLOG"; env -i PATH="$PATH" HOME="$ROOT/nohome" ZDOTDIR="$RZ" GIT_CONFIG_GLOBAL="$GIT_CONFIG_GLOBAL" GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0 SCANLOG="$SCANLOG" \
        GIT_CONFIG_COUNT=1 GIT_CONFIG_VALUE_0="$HK" zsh -c 'cd "$1" && git push -q origin main </dev/null 2>&1' _ "$W"; rc=$?
    eq "14 scrubbed KEY_0 + zshenv guard: secret push refused rc" 1 $rc; eq "14 scrubbed KEY_0 + zshenv guard: not landed" no "$(unset GIT_CONFIG_COUNT GIT_CONFIG_VALUE_0; pushed)"; eq "14 scrubbed KEY_0 + zshenv guard: scanned exactly once" 1 "$(nscans)"
    ( unset GIT_CONFIG_COUNT GIT_CONFIG_VALUE_0; git reset -q --hard HEAD~1; cm clean c.txt )
    : > "$SCANLOG"; env -i PATH="$PATH" HOME="$ROOT/nohome" ZDOTDIR="$RZ" GIT_CONFIG_GLOBAL="$GIT_CONFIG_GLOBAL" GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0 SCANLOG="$SCANLOG" \
        GIT_CONFIG_COUNT=1 GIT_CONFIG_VALUE_0="$HK" zsh -c 'cd "$1" && git push -q origin main </dev/null 2>&1' _ "$W"; rc=$?
    eq "14 scrubbed KEY_0 + zshenv guard: clean push rc" 0 $rc; eq "14 scrubbed KEY_0 + zshenv guard: clean push landed" yes "$(unset GIT_CONFIG_COUNT GIT_CONFIG_VALUE_0; pushed)"; eq "14 scrubbed KEY_0 + zshenv guard: clean push scanned exactly once" 1 "$(nscans)"
else
    echo "INFO scrubbed-KEY zshenv rows skipped (set ZSHENV_GUARD to a file holding the zshenv guard block)"
fi
unset GIT_CONFIG_COUNT GIT_CONFIG_VALUE_0; forced
# the scan script missing: the config hook cannot run, so the push is refused (fail closed, never an unscanned push)
mkrepo r7miss; cm one a.txt; mv "$HK/ggshield-prepush-scan" "$HK/ggshield-prepush-scan.away" 2>/dev/null && {
    git push -q origin main </dev/null 2>/dev/null; rc=$?; mv "$HK/ggshield-prepush-scan.away" "$HK/ggshield-prepush-scan"
    if [ "$rc" -ne 0 ]; then ok "14 scan script missing: push refused (rc $rc)"; else bad "14 scan script missing: push went through"; fi
    eq "14 scan script missing: not landed" no "$(pushed)"; } || echo "INFO scan-script-missing row skipped (folder not writable: expected for the installed root-owned folder)"
# the forced folder's pre-push never scans: no ggshield call when only it runs
mkrepo r7chain; : > "$SCANLOG"; printf 'refs/heads/main %s refs/heads/main %s\n' "$(git rev-parse HEAD)" "$(printf '0%.0s' $(seq 40))" | "$HK/pre-push" origin "$W.git" >/dev/null 2>&1; eq "14 the folder's pre-push alone never scans" 0 "$(nscans)"

# ---- 15. round 8 fallback: when git did not run OUR scan as the config hook in this push, the folder's pre-push scans once itself.
# Never none, never twice. (Forced env stays on; the global config is the thing that is taken away or overridden.)
forced
mkrepo r8plain; L=$ROOT/r8plain.log; printf '#!/bin/sh\necho "plain-pre-push $1" >> "%s"\n' "$L" > .git/hooks/pre-push; chmod +x .git/hooks/pre-push
r8n=0
r8push() { # LABEL FALLBACK(1|0)  [git args before push...]: clean push (1 scan, landed, repo hook once), then a secret push (refused, 1 scan, not landed)
    lab=$1; fb=$2; shift 2; r8n=$((r8n+1))
    cm "clean $r8n" "c$r8n.txt"; : > "$SCANLOG"; : > "$L"; git "$@" push -q origin main </dev/null 2>/dev/null; rc=$?
    eq "15 $lab: clean push rc" 0 $rc; eq "15 $lab: clean push landed" yes "$(pushed)"; eq "15 $lab: scanned exactly once" 1 "$(nscans)"; eq "15 $lab: repo pre-push once" 1 "$(grep -c '^plain-pre-push' "$L")"
    cms "$SEC" "s$r8n.env"; : > "$SCANLOG"; : > "$L"; git "$@" push -q origin main </dev/null 2>/dev/null; rc=$?
    eq "15 $lab: secret push refused rc" 1 $rc; eq "15 $lab: secret push not landed" no "$(pushed)"; eq "15 $lab: secret scanned exactly once" 1 "$(nscans)"
    # the fallback scan runs inside the folder's pre-push, ahead of the chain, so a refusal stops the repo's own hook; with the config hook the repo hook still runs (r7)
    [ "$fb" = 1 ] && eq "15 $lab: repo pre-push did not run after a refused fallback scan" 0 "$(grep -c '^plain-pre-push' "$L")"
    git reset -q --hard HEAD~1
}
GG=$GIT_CONFIG_GLOBAL
export GIT_CONFIG_GLOBAL=/dev/null; r8push "global config gone (GIT_CONFIG_GLOBAL=/dev/null)" 1; GIT_CONFIG_GLOBAL=$GG; export GIT_CONFIG_GLOBAL
git config hook.ggscan.enabled false; r8push "repo-local hook.ggscan.enabled=false" 1; git config --unset hook.ggscan.enabled
git config hook.ggscan.command true; r8push "repo-local hook.ggscan.command=true" 1; git config --unset hook.ggscan.command
r8push "git -c hook.ggscan.enabled=false" 1 -c hook.ggscan.enabled=false
r8push "git -c hook.ggscan.command=true" 1 -c hook.ggscan.command=true
# control: the config hook is there and ours, so the folder's pre-push only chains (one scan)
r8push "control (config hook present)" 0
# the folder's pre-push run alone: scans only when the config hook is not listed
mkrepo r8chain; cm unpushed u.txt; refs=$(printf 'refs/heads/main %s refs/heads/main %s\n' "$(git rev-parse HEAD)" "$(printf '0%.0s' $(seq 40))")
: > "$SCANLOG"; printf '%s' "$refs" | GIT_CONFIG_GLOBAL=/dev/null "$HK/pre-push" origin "$W.git" >/dev/null 2>&1; eq "15 the folder's pre-push alone WITHOUT the config hook scans once" 1 "$(nscans)"
: > "$SCANLOG"; printf '%s' "$refs" | "$HK/pre-push" origin "$W.git" >/dev/null 2>&1; eq "15 the folder's pre-push alone WITH the config hook scans 0 times (the config hook would)" 0 "$(nscans)"

# ---- 16. round 35: a key ggshield never gets, because of a NUL byte in the file, is refused (install.sh runs this suite, so an install without the check fails).
# The stub finds nothing in either file; only ggshield-precheck.py's NUL check refuses them, and its words are checked. No exceptions file can list these: the content is new each run.
mkrepo nul; NULTXT="$SEC $$ $(date +%s)"
nulrow() { # LABEL FILE WORDS: FILE (already written) is refused at the commit, and at the push when the commit scan was passed by
    git add -A; out=$(git commit -q -m nul </dev/null 2>&1); rc=$?
    if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q "$2 (sha-256 [0-9a-f]*) has a NUL byte $3"; then ok "16 $1: commit refused for the NUL byte"; else bad "16 $1: commit not refused for the NUL byte" "rc $rc"; fi
    git add -A; git commit -q --no-verify --allow-empty -m nul </dev/null 2>/dev/null; out=$(git push -q origin main </dev/null 2>&1); rc=$?
    if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q "$2 (sha-256 [0-9a-f]*) has a NUL byte $3"; then ok "16 $1: push refused for the NUL byte"; else bad "16 $1: push not refused for the NUL byte" "rc $rc"; fi
    eq "16 $1: not landed" no "$(pushed)"; git reset -q --hard origin/main
}
printf 'k=\0\n%s\n' "$NULTXT" > early.env; nulrow "a key behind an early NUL byte" early.env "in its first 8000 bytes"
python3 -c 'import sys; open("late.env","wb").write((b"x"*79+b"\n")*101+sys.argv[1].encode("utf-16-le"))' "$NULTXT"; nulrow "a UTF-16 key after 8080 bytes of text" late.env "after its first 8000 bytes"
printf '\211PNG\r\n\032\n\0\0\0\rIHDR' > dot.png; git add -A; git commit -q -m png </dev/null 2>/dev/null; git push -q origin main </dev/null 2>/dev/null; eq "16 a PNG (known media) still lands" yes "$(pushed)"

# ---- 13. speed of a wrapper with nothing to chain (reference-transaction, no repo hook)
mkrepo speed; cm one a.txt; t0=$(python3 -c 'import time;print(time.time())')
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do printf 'prepared\n' | "$HK/reference-transaction" prepared; done
t1=$(python3 -c 'import time;print(time.time())'); python3 -c "print('INFO reference-transaction wrapper, no repo hook: %.0f ms per call' % (($t1-$t0)*50))"

cd /tmp || exit 2
echo; if [ "$FAILS" -eq 0 ]; then echo "ALL PASS"; else echo "$FAILS FAILED"; fi
printf 'scratch: %s\n' "$ROOT"
[ "$FAILS" -eq 0 ]
