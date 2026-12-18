#!/bin/bash
# test-r27.sh -- round 27 rows (10 Dec 2026, runcove-0cn27.256.8): (G) the install never leaves hook.ggscan.event without hook.ggscan.command in a config
# file, so a push to a file:// or path remote no longer aborts; (S) with many remote tips the scan still passes a clean commit and refuses a planted secret, and
# a stdout or stderr that cannot be written (closed, or a full non-blocking pipe: "Resource temporarily unavailable") never turns a scan into a pass.
#   bash test-r27.sh r27 [WORKDIR]            this tree: every row PASS
#   TREE=<an older ggscan folder> bash test-r27.sh old [WORKDIR]    the same rows against that tree: the [red-on-old] rows FAIL (the others are gap rows)
# Rows: G1 fresh home: ~/.gitconfig and the Homebrew git's system file each hold the event and the command together or neither (the install writes neither)
#       G2 an earlier install's event is removed from both [red-on-old]; G3 core.hooksPath and the credential helper survive
#       G4 clean push over file:// from a CLEARED environment: rc 0, one scan, no "must be configured" [red-on-old]; G5 the same over a plain path [red-on-old]
#       G6 the same with the forced GIT_CONFIG_* environment [red-on-old]; G7 a commit that adds a secret is refused with a scan message, not the abort [red-on-old]; G7B the same with the forced environment [gap row]
#       G8 undo-user.sh --command-only puts event and command back together; G9 dot_gitconfig.tmpl names no event without a command [red-on-old]
#       S1 a clean commit over a remote with many refs passes with one scan; S2 a planted secret over the same range is refused with one scan [gap rows]
#       F1-F4 stderr or stdout closed or full: the scan still runs and a planted secret is still refused (rc != 0); a clean commit still passes when stderr is the broken stream
# Runs a TEST COPY of the hooks folder with a stub ggshield (the real one needs the vault proxy). No sudo, no install, no network; the real git configs are not touched.
V=${1:?r27 or old}
SRC=$(cd "$(dirname "$0")" && pwd -P)
TREE=${TREE:-$SRC}
W=${2:-/private/tmp/qd-scratch/jm-gg27-suite/t-$V}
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
# stub ggshield: logs one "scan" line per run; reports an incident for a commit whose diff holds PLANTED-SECRET-MARKER (exit 1), else none (exit 0)
cat > "$STUB/ggshield" <<'PYEOF'
#!/usr/bin/env python3
import sys, os, json, subprocess, re
a = sys.argv[1:]
if a[:1] == ["--version"]:
    print("ggshield, version 1.57.0"); sys.exit(0)
with open(os.environ["SCANLOG"], "a") as f:
    f.write("scan\n")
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
print(json.dumps({"type": "commit-range", "total_incidents": total, "scans": scans}))
sys.exit(1 if total else 0)
PYEOF
chmod 755 "$STUB/ggshield"
HD=$W/h/ggshield-git-hooks
mkdir -p "$W/h" && . "$SRC/render-test-scan.sh" && render_hooks_copy "$TREE/files" "$HD" "$STUB:/usr/local/bin:/usr/bin" || exit 2
OLDHOME=${INPUTS:-${TMPDIR:-/tmp}/ggscan-inputs-r6}
[ -f "$OLDHOME/zshenv.orig" ] || sh "$SRC/fixtures-r6/make-inputs.sh" "$OLDHOME" || { echo "cannot build the fake home inputs in $OLDHOME" >&2; exit 2; }
# a fake home in the shape of the live one (the three files apply-user.sh edits) and a scratch system git config standing in for /opt/homebrew/etc/gitconfig
mkhome() { H=$W/$1; mkdir -p "$H/Library/LaunchAgents" "$H/Library/Application Support/ggshield"
    cp -p "$OLDHOME/zshenv.orig" "$H/.zshenv"; sed "s|$OLDHOME/fakehome|$H|g" "$OLDHOME/plist.orig" > "$H/Library/LaunchAgents/dev.runcove.git-hookspath.plist"; cp -p "$OLDHOME/gitconfig.orig" "$H/.gitconfig"
    SG=$W/sysgc-$1; printf '[credential]\n\thelper = osxkeychain\n' > "$SG"; }
# round 29: ETCSC stands in for the root-owned /etc/gitconfig (install.sh's block: event and command); apply-user.sh adds an include of it to the system file. Only a tree whose apply-user.sh knows
# --etc-gitconfig gets the option, so the round-29 rows run against an older tree and are red there.
ETCSC=$W/etc-gitconfig; printf '# BEGIN ggshield-prepush\n[hook "ggscan"]\n\tevent = pre-push\n\tcommand = %s/ggshield-prepush-scan\n# END ggshield-prepush\n' "$HD" > "$ETCSC"
ETCOPT=; ! grep -q -- '--etc-gitconfig' "$TREE/apply-user.sh" || ETCOPT="--etc-gitconfig $ETCSC"
apply() { sh "$TREE/apply-user.sh" --prefix "$HD" --home "$H" --no-launchctl --system-gits "$BREW" --git-env GIT_CONFIG_SYSTEM="$SG" $ETCOPT > "$W/$1.log" 2>&1 </dev/null; }

# ---- G1 / G3: a fresh home
mkhome g1; apply g1; RC=$?
row G1-TOGETHER green-both "apply-user.sh (rc $RC): ~/.gitconfig and the system file hold the event and the command together, or neither" bash -c 'together() { local e=1 c=1; git config --file "$1" --get-all hook.ggscan.event >/dev/null 2>&1 && e=0; git config --file "$1" --get-all hook.ggscan.command >/dev/null 2>&1 && c=0; [ "$e" -eq "$c" ]; }; [ "$3" -eq 0 ] && together "$1" && together "$2"' _ "$H/.gitconfig" "$SG" "$RC"
row G1-NEITHER red-on-old "the install writes neither key to either file (a user-owned file must not name the command; the system file's include of /etc/gitconfig is not a key)" bash -c '! git config --file "$1" --get-regexp "^hook[.]ggscan[.]" >/dev/null 2>&1 && ! git config --file "$2" --get-regexp "^hook[.]ggscan[.]" >/dev/null 2>&1' _ "$H/.gitconfig" "$SG"
row G3-KEPT green-both "core.hooksPath in ~/.gitconfig names the folder and the system file keeps its credential helper" bash -c '[ "$(git config --file "$1" core.hooksPath)" = "$3" ] && [ "$(git config --file "$2" credential.helper)" = osxkeychain ]' _ "$H/.gitconfig" "$SG" "$HD"

# ---- G2: an earlier install left the event in both files (the state of this Mac on 10 Dec 2026)
mkhome g2; git config --file "$H/.gitconfig" hook.ggscan.event pre-push; git config --file "$SG" hook.ggscan.event pre-push
apply g2; RC=$?
row G2-UPGRADE red-on-old "an event left by an earlier install is removed from ~/.gitconfig and the system file (rc $RC)" bash -c '[ "$3" -eq 0 ] && ! git config --file "$1" --get-regexp "^hook[.]ggscan[.]" >/dev/null 2>&1 && ! git config --file "$2" --get-regexp "^hook[.]ggscan[.]" >/dev/null 2>&1' _ "$H/.gitconfig" "$SG" "$RC"

# ---- G4-G7: pushes with the config the install left (the G2 home, which went through the upgrade). One bare remote, one working repo.
URL=$W/rem.git; D=$W/d
g init -q -b main --bare "$URL" && g init -q -b main "$D" && g -C "$D" config user.email t@t && g -C "$D" config user.name t && g -C "$D" config commit.gpgsign false \
    && g -C "$D" remote add origin "$URL" && echo base > "$D/a.txt" && g -C "$D" add -A && g -C "$D" commit -q -m base && g -C "$D" push -q origin main || { echo "fixture failed" >&2; exit 2; }
n=0
# newcommit [secret]: one new commit on main
newcommit() { n=$((n+1)); if [ "${1:-}" = secret ]; then echo "PLANTED-SECRET-MARKER $n" > "$D/s$n.txt"; else echo "c$n" > "$D/c$n.txt"; fi; g -C "$D" add -A && g -C "$D" commit -q -m "c$n"; }
FORCED=(GIT_CONFIG_COUNT=5 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="$HD" GIT_CONFIG_KEY_1=hook.ggscan.command GIT_CONFIG_VALUE_1="$HD/ggshield-prepush-scan"
        GIT_CONFIG_KEY_2=hook.ggscan.event GIT_CONFIG_VALUE_2=pre-push GIT_CONFIG_KEY_3=hook.ggscan.enabled GIT_CONFIG_VALUE_3=true GIT_CONFIG_KEY_4=hook.pre-push.enabled GIT_CONFIG_VALUE_4=true)
# push ROW URL [VAR=VAL...]: git push from an environment holding only HOME (the G2 home), the system file and the extra variables; sets RC, SCANS and the log
push() { local r=$1 u=$2; shift 2; : > "$W/logs/$r.scan"
    ( cd "$D" && g remote set-url origin "$u" && env -i PATH="$STUB:$GITPATH" HOME="$H" TMPDIR="$W/tmp" SCANLOG="$W/logs/$r.scan" GIT_TERMINAL_PROMPT=0 GIT_CONFIG_SYSTEM="$SG" "$@" "$BREW" push origin main ) > "$W/logs/$r.out" 2>&1 </dev/null
    RC=$?; SCANS=$(grep -c '^scan$' "$W/logs/$r.scan"); }
abort() { grep -q 'must be configured' "$W/logs/$1.out"; }
clean_ok() { [ "$RC" -eq 0 ] && [ "$SCANS" -eq 1 ] && ! abort "$1"; }
newcommit; push G4 "file://$URL";                    row G4-FILE-CLEARED red-on-old "clean push to a file:// remote from a cleared environment: rc $RC, $SCANS scan(s), $(abort G4 && echo 'the must-be-configured abort' || echo 'no abort')" clean_ok G4
newcommit; push G5 "$URL";                           row G5-PATH-CLEARED red-on-old "clean push to a plain path remote from a cleared environment: rc $RC, $SCANS scan(s), $(abort G5 && echo 'the must-be-configured abort' || echo 'no abort')" clean_ok G5
newcommit; push G6 "file://$URL" "${FORCED[@]}";     row G6-FILE-FORCED red-on-old "clean push to a file:// remote with the forced GIT_CONFIG_* environment: rc $RC, $SCANS scan(s), $(abort G6 && echo 'the must-be-configured abort' || echo 'no abort')" clean_ok G6
newcommit; push G6b "$URL" "${FORCED[@]}";           row G6B-PATH-FORCED green-both "clean push to a plain path remote with the forced GIT_CONFIG_* environment: rc $RC, $SCANS scan(s), $(abort G6b && echo 'the must-be-configured abort' || echo 'no abort')" clean_ok G6b
refused() { [ "$RC" -ne 0 ] && [ "$SCANS" -ge 1 ] && ! abort "$1" && grep -q 'the push is refused' "$W/logs/$1.out"; }
newcommit secret; push G7 "file://$URL";             row G7-SECRET-CLEARED red-on-old "a commit adding a secret is refused with the scan's message (rc $RC, $SCANS scan(s)), not the abort" refused G7
newcommit secret; push G7b "file://$URL" "${FORCED[@]}"; row G7B-SECRET-FORCED green-both "the same with the forced environment (rc $RC, $SCANS scan(s))" refused G7b


# ---- R: round 29 (security's blocker): Homebrew git with HOME present, NO forced environment, and a repo with its OWN core.hooksPath (husky, lefthook): the hook chain's pre-push
# does not run there, so the config hook (event + command from the root-owned /etc/gitconfig through the system file's include) is the only scan. Stub ggshield; the planted secret is the stub's marker.
HK=$W/hk; HURL=$W/hk.git
g init -q -b main --bare "$HURL" && g init -q -b main "$HK" && g -C "$HK" config user.email t@t && g -C "$HK" config user.name t && g -C "$HK" config commit.gpgsign false \
    && g -C "$HK" remote add origin "$HURL" && mkdir "$HK/.husky" && printf '#!/bin/sh\necho husky >> "$HUSKYLOG"\nexit 0\n' > "$HK/.husky/pre-push" && chmod 755 "$HK/.husky/pre-push" \
    && g -C "$HK" config core.hooksPath .husky && echo base > "$HK/a.txt" && g -C "$HK" add -A && g -C "$HK" commit -q -m base && g -C "$HK" push -q origin main || { echo "R fixture failed" >&2; exit 2; }
rn=0
hpush() { local r=$1 kind=$2; shift 2; rn=$((rn+1)); : > "$W/logs/$r.scan"; : > "$W/logs/$r.husky"; g -C "$HK" reset -q --hard origin/main   # a refused commit from the row before stays out of this range
    if [ "$kind" = secret ]; then echo "PLANTED-SECRET-MARKER r$rn" > "$HK/r$rn.txt"; else echo "r$rn" > "$HK/r$rn.txt"; fi
    g -C "$HK" add -A && g -C "$HK" commit -q -m "r$rn"
    ( cd "$HK" && env -i PATH="$STUB:$GITPATH" HOME="$H" TMPDIR="$W/tmp" SCANLOG="$W/logs/$r.scan" HUSKYLOG="$W/logs/$r.husky" GIT_TERMINAL_PROMPT=0 GIT_CONFIG_SYSTEM="$SG" "$@" "$BREW" push origin main ) > "$W/logs/$r.out" 2>&1 </dev/null
    RC=$?; SCANS=$(grep -c '^scan$' "$W/logs/$r.scan"); }
mkhome r1; apply r1; ARC=$?
hpush R1 clean;  row R1-HUSKY-CLEAN red-on-old "repo-local core.hooksPath, HOME present, no forced env, Homebrew git: a clean push runs ONE scan and goes out (rc $RC, $SCANS scan(s); apply rc $ARC)" bash -c '[ "$1" -eq 0 ] && [ "$2" -eq 1 ] && [ "$3" -eq 0 ]' _ "$RC" "$SCANS" "$ARC"
# refused_kept ROW: the scan's refusal message, and the bare remote's main did not move (HB before, HA after); refused_once also wants exactly one scan
refused_kept() { refused "$1" && [ "$HB" = "$HA" ]; }
refused_once() { refused_kept "$1" && [ "$SCANS" -eq 1 ]; }
HB=$(g -C "$HURL" rev-parse refs/heads/main)
hpush R2 secret; HA=$(g -C "$HURL" rev-parse refs/heads/main)
row R2-HUSKY-SECRET red-on-old "the same with a planted secret: refused with the scan's message (rc $RC, $SCANS scan(s)), the bare remote's main $([ "$HB" = "$HA" ] && echo unchanged || echo MOVED)" refused_kept R2
hpush R3 clean "${FORCED[@]}"; row R3-HUSKY-FORCED green-both "the same repo with the forced environment as well: a clean push goes out (rc $RC, $SCANS scan(s))" bash -c '[ "$1" -eq 0 ] && [ "$2" -ge 1 ]' _ "$RC" "$SCANS"

# ---- W: round 30 (security's FIX_THEN_SHIP on round 29), fix 2: a repo's own config switches the scan off with hook.pre-push.enabled=false or hook.ggscan.enabled=false. Homebrew git 2.56 honours the first
# (Apple Git 2.54 ignores the event-level key, measured 10 Dec 2026), both gits honour the second. With the forced environment (KEY_3 and KEY_4 pin both to true) the scan still runs once and a planted secret is
# refused; with NO forced environment nothing pins them against the repo's own .git/config: the named LIMIT row (0 scans there).
for wk in hook.pre-push.enabled hook.ggscan.enabled; do
    g -C "$HK" config "$wk" false
    HB=$(g -C "$HURL" rev-parse refs/heads/main)
    hpush "W-$wk-s" secret "${FORCED[@]}"; HA=$(g -C "$HURL" rev-parse refs/heads/main)
    row "W-SECRET-$wk" green-both "repo-local $wk=false with the forced environment: a planted secret is refused (rc $RC, $SCANS scan(s)), the bare remote's main $([ "$HB" = "$HA" ] && echo unchanged || echo MOVED)" refused_once "W-$wk-s"
    hpush "W-$wk-c" clean "${FORCED[@]}"
    row "W-CLEAN-$wk" green-both "repo-local $wk=false with the forced environment: a clean push still runs ONE scan and goes out (rc $RC, $SCANS scan(s))" bash -c '[ "$1" -eq 0 ] && [ "$2" -eq 1 ]' _ "$RC" "$SCANS"
    hpush "W-$wk-n" secret
    row "W-LIMIT-$wk" limit "NAMED LIMIT: repo-local $wk=false and NO forced environment: nothing pins it, the Homebrew git runs $SCANS scan(s) and the secret goes out (rc $RC)" bash -c '[ "$1" -eq 0 ] && [ "$2" -eq 0 ]' _ "$RC" "$SCANS"
    g -C "$HK" config --unset "$wk"
done
# apply-user.sh WARNS when ~/.gitconfig or the system file sets either key false, or any hook.pre-push.* key [red-on-old]
mkhome w1; git config --file "$SG" hook.pre-push.enabled false; git config --file "$H/.gitconfig" hook.ggscan.enabled false
apply w1; RC=$?
row W-APPLY-WARNS red-on-old "apply-user.sh (rc $RC) warns about hook.pre-push.enabled=false in the system file and hook.ggscan.enabled=false in ~/.gitconfig" bash -c '[ "$1" -eq 0 ] && grep -q "WARNING: the system config of .* sets a hook.pre-push" "$2" && grep -q "WARNING: .*/.gitconfig sets hook.ggscan.enabled to false" "$2"' _ "$RC" "$W/w1.log"
# round 31: an empty (or other) hook.ggscan.event: in ~/.gitconfig apply-user.sh already removes it (--unset-all, as for any event or command there), in the XDG file it only warns [red-on-old]
mkhome w3; printf '[hook "ggscan"]\n\tevent =\n' >> "$H/.gitconfig"; mkdir -p "$H/.config/git"; printf '[hook "ggscan"]\n\tevent = pre-commit\n' > "$H/.config/git/config"
apply w3; RC=$?
row W-APPLY-EVENT red-on-old "apply-user.sh (rc $RC) warns about an extra hook.ggscan.event in the XDG config, and ~/.gitconfig's empty one is gone" bash -c '[ "$1" -eq 0 ] && grep -q "WARNING: .*/.config/git/config sets hook.ggscan.event to an empty" "$2" && ! git config --file "$3" --get-all hook.ggscan.event >/dev/null 2>&1' _ "$RC" "$W/w3.log" "$H/.gitconfig"
mkhome w2; apply w2; RC=$?
row W-APPLY-QUIET green-both "apply-user.sh on a clean home (rc $RC) warns about neither key" bash -c '[ "$1" -eq 0 ] && ! grep -q "sets a hook.pre-push\|enabled to false\|hook.ggscan.event to" "$2"' _ "$RC" "$W/w2.log"

# ---- G8: --command-only puts the pair back together (from the state the install leaves: neither key in either file)
mkhome g8; sh "$TREE/undo-user.sh" --prefix "$HD" --home "$H" --no-launchctl --command-only --system-gits "$BREW" --git-env GIT_CONFIG_SYSTEM="$SG" > "$W/g8u.log" 2>&1 </dev/null; RC=$?
row G8-COMMAND-ONLY red-on-old "undo-user.sh --command-only (rc $RC) leaves ~/.gitconfig and the system file with the event AND the command" bash -c '[ "$3" -eq 0 ] && for f in "$1" "$2"; do git config --file "$f" --get-all hook.ggscan.event >/dev/null 2>&1 && git config --file "$f" --get-all hook.ggscan.command >/dev/null 2>&1 || exit 1; done' _ "$H/.gitconfig" "$SG" "$RC"

# G8B (round 30 nit): the keys first, the include last. A git whose command write fails keeps its include (it is never left with neither).
mkhome g8b; apply g8b; WG=$W/wrapgit; printf '#!/bin/sh\ncase "$*" in *"--replace-all hook.ggscan.command"*) echo "wrapgit: refusing the command write" >&2; exit 1 ;; esac\nexec %s "$@"\n' "$BREW" > "$WG"; chmod 755 "$WG"
sh "$TREE/undo-user.sh" --prefix "$HD" --home "$H" --no-launchctl --command-only --system-gits "$WG" --git-env GIT_CONFIG_SYSTEM="$SG" ${ETCOPT:+--etc-gitconfig "$ETCSC"} > "$W/g8b.log" 2>&1 </dev/null; RC=$?
row G8B-ORDER red-on-old "undo-user.sh --command-only with a failing command write (rc $RC, want != 0) keeps the system file's include of /etc/gitconfig" bash -c '[ "$1" -ne 0 ] && [ "$(git config --file "$2" --get-all include.path)" = "$3" ]' _ "$RC" "$SG" "$ETCSC"

# ---- G9: the dotfiles template (chezmoi renders ~/.gitconfig from it)
row G9-TEMPLATE red-on-old "dot_gitconfig.tmpl writes no hook.ggscan event anywhere in the section (it never held the command)" bash -c '! awk "/^\\[hook \\\"ggscan\\\"\\]/ {s=1; next} /^\\[/ {s=0} s && /^[[:space:]]*(event|command)[[:space:]]*=/ {f=1} END {exit !f}" "$1"' _ "$TREE/../dot_gitconfig.tmpl"

# ---- S: a many-ref remote scans normally; unwritable stderr/stdout never turn a scan into a pass
# a remote with 61 distinct tips (main plus r1..r60), then one new commit on a new branch: the scan's range is the tip and 61 ^<sha>
# (round 28: the judge is a pinned copy of runcove's, so the count-instead-of-^sha change is not tested here)
S=$W/s; SURL=$W/s.git
g init -q -b main --bare "$SURL" && g init -q -b main "$S" && g -C "$S" config user.email t@t && g -C "$S" config user.name t && g -C "$S" config commit.gpgsign false && g -C "$S" remote add origin "$SURL" \
    && echo base > "$S/a.txt" && g -C "$S" add -A && g -C "$S" commit -q -m B || { echo "S fixture failed" >&2; exit 2; }
SB=$(g -C "$S" rev-parse HEAD); TREEID=$(g -C "$S" rev-parse 'HEAD^{tree}')
for i in $(seq 1 60); do g -C "$S" update-ref "refs/heads/r$i" "$(g -C "$S" commit-tree "$TREEID" -p "$SB" -m "r$i")"; done
g -C "$S" push -q origin 'refs/heads/*:refs/heads/*' || { echo "S push fixture failed" >&2; exit 2; }
NTIPS=$(g -C "$S" ls-remote --heads origin | wc -l | tr -d ' ')
# addcommit [secret]: one new commit directly on the base commit (so an earlier planted secret is not in this range); sets LOC
sn=0
addcommit() { sn=$((sn+1)); g -C "$S" checkout -q -B work "$SB" || return 1; if [ "${1:-}" = secret ]; then echo "PLANTED-SECRET-MARKER $sn" > "$S/p$sn.txt"; else echo "k$sn" > "$S/k$sn.txt"; fi; g -C "$S" add -A && g -C "$S" commit -q -m "k$sn" && LOC=$(g -C "$S" rev-parse HEAD); }
# hook ROW WRAP: the scan run as git runs it (ref line on stdin, remote name and URL as arguments); WRAP is a command prefix that arranges stdout/stderr
Z=0000000000000000000000000000000000000000
hook() { local r=$1; shift; : > "$W/logs/$r.scan"
    ( cd "$S" && printf 'refs/heads/feat %s refs/heads/feat %s\n' "$LOC" "$Z" | env -i PATH="$STUB:$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null \
        GIT_TERMINAL_PROMPT=0 TMPDIR="$W/tmp" SCANLOG="$W/logs/$r.scan" "$@" sh "$HD/ggshield-prepush-scan" origin "$SURL" ) > "$W/logs/$r.out" 2> "$W/logs/$r.err" </dev/null
    RC=$?; SCANS=$(grep -c '^scan$' "$W/logs/$r.scan"); }
addcommit; hook S1
row S1-CLEAN green-both "clean scan of a range with $NTIPS excluded remote tips: rc $RC, $SCANS scan" bash -c '[ "$1" -eq 0 ] && [ "$2" -eq 1 ]' _ "$RC" "$SCANS"
addcommit secret; hook S2
row S2-FINDING green-both "scan of a planted secret over the same range: refused (rc $RC), $SCANS scan" bash -c '[ "$1" -ne 0 ] && [ "$2" -eq 1 ]' _ "$RC" "$SCANS"

# a command run with ONE of its streams closed or full: fd 1 or 2 closed (>&- / 2>&-), or the write end of a pipe nobody reads, full, non-blocking (EAGAIN, as in the real push)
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
hookw() { # ROW MODE: MODE = e-closed | o-closed | e-full | o-full
    local r=$1 m=$2; : > "$W/logs/$r.scan"
    local base=(env -i PATH="$STUB:$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 TMPDIR="$W/tmp" SCANLOG="$W/logs/$r.scan" sh "$HD/ggshield-prepush-scan" origin "$SURL")
    cd "$S" || return 2
    case $m in
    e-closed) printf 'refs/heads/feat %s refs/heads/feat %s\n' "$LOC" "$Z" | "${base[@]}" 2>&- >/dev/null ;;
    o-closed) printf 'refs/heads/feat %s refs/heads/feat %s\n' "$LOC" "$Z" | "${base[@]}" >&- 2>/dev/null ;;
    e-full) printf 'refs/heads/feat %s refs/heads/feat %s\n' "$LOC" "$Z" | python3 -I "$W/fullpipe.py" 2 "${base[@]}" ;;
    o-full) printf 'refs/heads/feat %s refs/heads/feat %s\n' "$LOC" "$Z" | python3 -I "$W/fullpipe.py" 1 "${base[@]}" ;;
    esac
    RC=$?; SCANS=$(grep -c '^scan$' "$W/logs/$r.scan"); cd "$W" || return 2; }
fn=0
for m in e-closed e-full o-closed o-full; do
    fn=$((fn+1))
    # A clean commit must still pass when STDERR cannot be written. When STDOUT cannot be written the scan is refused even for a clean commit (bash keeps the
    # failed echo's text in its buffer and the next $(...) child flushes it into the verdict: measured 10 Dec 2026, "scanning N commit(s)" inside the verdict).
    # That is a false refusal (fails closed), outside this change; no row asserts a pass there, only the guard below. (Fixed in round 33: ggshield-prepush-scan's
    # words on stdout go through _ggshield_say, and test-r33.sh rows O1/O2 assert the pass for a closed and a full stdout.)
    case $m in e-*) addcommit; hookw "F${fn}a" "$m"
        row "F${fn}a-CLEAN-$m" green-both "stream $m: a clean commit still runs the scan (rc $RC, $SCANS scan) and passes" bash -c '[ "$1" -eq 0 ] && [ "$2" -eq 1 ]' _ "$RC" "$SCANS" ;; esac
    addcommit secret; hookw "F${fn}b" "$m"
    row "F${fn}b-SECRET-$m" green-both "stream $m: a planted secret still runs the scan (rc $RC, $SCANS scan) and is refused, never rc 0" bash -c '[ "$1" -ne 0 ] && [ "$2" -eq 1 ]' _ "$RC" "$SCANS"
done
echo "== $V: $pass PASS $fail FAIL"
[ "$fail" -eq 0 ]
