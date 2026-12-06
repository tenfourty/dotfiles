#!/bin/bash
# test-r15.sh -- round 15 rows: the pin set of runcove's cove-ci/scripts/ggshield-scan.sh (runcove #2071, 88789921bb1f) on every git call of the Mac scan.
#   bash test-r15.sh r15 [WORKDIR]      this tree: every row PASS
#   bash test-r15.sh r14snap [WORKDIR]  the round-14 snapshot (~/.local/share/ggshield-hooks-src.r14): rows tagged [red-on-r14] MUST FAIL,
#                                       rows tagged [green-both] pass on both
# ONLY="E K B-GRAFT-ENV X ..." runs sections (E = the environment rows, K = the 20 settings, B-* = behaviour rows, X = diff.external).
# No sudo, no install; WORKDIR must not exist or be empty; nothing is deleted.
# It runs files/ggshield-prepush-scan directly, in a scratch repository, with a stub ggshield (git show --raw -z --patch per commit like the real
# one; a FAKESECRET line after a `+++ b/` header = an incident) that logs what ITS git sees: the GIT_*/GG_* environment and the effective value
# of each of the 20 pinned settings. Rows read that log, or ask whether the stub found the secret, or whether the stub's `git show` output is
# byte-equal to the same `git show` run under the TEST'S OWN copy of the pin table (so a typo in the script's table is caught).
# Pin (landed ggshield-scan.sh pin_git_env)                                row(s)
#   unset GIT_CONFIG, _PARAMETERS, _COUNT, KEY_n, VALUE_n, GG_GIT_CONFIG,
#   GIT_EXTERNAL_DIFF, GIT_SHALLOW_FILE,
#   GIT_OBJECT_DIRECTORY, GIT_ALTERNATE_OBJECT_DIRECTORIES                  E-<NAME>; behaviour: B-SHALLOW
#   (GIT_DIR and GIT_COMMON_DIR were unset in round 15 and are KEPT again since round 16, so rows E-GIT_DIR, E-GIT_COMMON_DIR and B-GITDIR now
#    check that they are kept and that the repo they name is the one read; the round 16 rows are in test-r16.sh)
#   GIT_ATTR_NOSYSTEM, GIT_ATTR_SOURCE, GIT_NO_REPLACE_OBJECTS,
#   GIT_LITERAL_PATHSPECS, GIT_GRAFT_FILE                                   E-V-<NAME>; behaviour: B-ATTR-TREE, B-LITERAL, B-GRAFT-ENV, B-GRAFT-FILE
#   the 20 -c settings                                                      K-<key>, E-COUNT, E-TABLE; behaviour: B-ROOT, B-COPY, B-NOPREFIX, B-PRETTY, B-RELATIVE, B-ATTRFILE, B-BIG
#   diff.external refusal                                                   X1 X2 X3
V=${1:?r15 or r14snap}
SRC=$(cd "$(dirname "$0")" && pwd -P)
W=${2:-/private/tmp/qd-scratch/prepush-r15/run/t-$V}
case $V in
r15) TREE=$SRC ;;
r14snap) TREE=$(cd "$SRC/../ggshield-hooks-src.r14" && pwd -P) ;;
*) echo "r15 or r14snap" >&2; exit 2 ;;
esac
[ "$(id -u)" -ne 0 ] || { echo "run as the user, not root" >&2; exit 2; }
mkdir -p "$W" && [ -z "$(ls -A "$W")" ] || { echo "WORKDIR $W must be empty" >&2; exit 2; }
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
EMPTYTREE=4b825dc642cb6eb9a060e54bf8d69288fbee4904
# the test's own copy of the pin table (key value), in the landed order
PINS=("color.ui never" "color.diff never" "diff.noprefix false" "diff.mnemonicPrefix false" "diff.srcPrefix a/" "diff.dstPrefix b/" "diff.relative false"
      "core.hooksPath /dev/null" "core.attributesFile /dev/null" "core.bigFileThreshold 512m" "log.showRoot true" "diff.renames false" "format.pretty medium"
      "log.showSignature false" "core.trustctime true" "core.checkStat default" "core.fsmonitor false" "core.commitGraph false" "i18n.logOutputEncoding UTF-8"
      "core.useReplaceRefs false")
KEYS=$(for p in "${PINS[@]}"; do echo "${p%% *}"; done | tr '\n' ' ')

# ---- the stub ggshield
STUB=$W/stub; mkdir -p "$STUB" "$W/logs"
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
if os.environ.get("R15PATHSPEC") and commits:
    open(L + "/pathspec", "wb").write(subprocess.run(["git", "show", commits[0], "--raw", "-z", "--patch", "--", os.environ["R15PATHSPEC"]], capture_output=True).stdout)
print(json.dumps({"type": "commit-range", "total_incidents": tot, "scans": scans}))
sys.exit(1 if tot else 0)
PYEOF
chmod 755 "$STUB/ggshield"

# ---- fixtures: set D (repo), URL, LOC (pushed tip), REM (remote tip before), SSHA (the secret commit)
newrepo() { D=$W/$1; URL=$W/$1.git; g init -q --bare "$URL" && g init -q -b main "$D" && g -C "$D" config user.email t@t && g -C "$D" config user.name t \
    && g -C "$D" config commit.gpgsign false && g -C "$D" remote add origin "$URL"; }
commit() { g -C "$D" add -A && g -C "$D" commit -q -m "$1"; }
fx_basic() { newrepo "$1"; echo base > "$D/b.txt"; commit B; REM=$(g -C "$D" rev-parse HEAD); g -C "$D" push -q origin main
    echo FAKESECRET > "$D/s.txt"; commit S; SSHA=$(g -C "$D" rev-parse HEAD); echo clean > "$D/c.txt"; commit C; LOC=$(g -C "$D" rev-parse HEAD); }
fx_hide() { newrepo "$1"; echo base > "$D/b.txt"; commit B; REM=$(g -C "$D" rev-parse HEAD); g -C "$D" push -q origin main
    echo FAKESECRET > "$D/s.txt"; commit S; SSHA=$(g -C "$D" rev-parse HEAD); g -C "$D" rm -q s.txt; echo clean > "$D/c.txt"; commit C; LOC=$(g -C "$D" rev-parse HEAD); }   # the secret is in S, which C removes: C against B shows none
fx_root() { newrepo "$1"; echo FAKESECRET > "$D/s.txt"; commit R; LOC=$(g -C "$D" rev-parse HEAD); REM=0000000000000000000000000000000000000000; SSHA=$LOC; }
scan() { # ROW CWD [NAME=val ...]: the real scan run in CWD with the pushed ref line on stdin, the stub ggshield first on PATH; sets RC
    local row=$1 cwd=$2; shift 2
    ( cd "$cwd" && printf 'refs/heads/main %s refs/heads/main %s\n' "$LOC" "$REM" | env -i PATH="$STUB:$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null \
        GIT_TERMINAL_PROMPT=0 R15LOG="$W/logs/$row" R15KEYS="$KEYS" "$@" sh "$W/hk-test/ggshield-prepush-scan" origin "$URL" ) > "$W/logs/$row.out" 2>&1 </dev/null
    RC=$?; }
ran() { [ -f "$W/logs/$1/env" ]; }                                  # the stub ggshield was reached
absent() { ran "$1" && ! grep -q "^ENV $2=" "$W/logs/$1/env"; }     # ROW NAME: not in the stub's environment
val() { ran "$1" && grep -qxF "ENV $2=$3" "$W/logs/$1/env"; }
cfg() { ran "$1" && grep -qxF "CFG $2=$3" "$W/logs/$1/env"; }
found() { [ "$RC" -ne 0 ] && ran "$1" && grep -q 'a secret:' "$W/logs/$1.out"; }   # ROW: refused because the stub's git show found the secret
refused() { [ "$RC" -ne 0 ] && ! ran "$1" && grep -q 'diff.external is set' "$W/logs/$1.out"; }
tab() { local i=0 p; for p in "${PINS[@]}"; do echo "ENV GIT_CONFIG_KEY_$i=${p%% *}"; echo "ENV GIT_CONFIG_VALUE_$i=${p#* }"; i=$((i+1)); done | sort; }
tabeq() { ran "$1" && [ "$(grep -E '^ENV GIT_CONFIG_(KEY|VALUE)_[0-9]+=' "$W/logs/$1/env" | sort)" = "$(tab)" ]; }
canon() { # DIR SHA [git show args]: the same git show under the test's own pins
    local d=$1 s=$2; shift 2; local a=() p
    for p in "${PINS[@]}"; do a+=(-c "${p%% *}=${p#* }"); done
    ( cd "$d" && env -i PATH=$GITPATH HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_ATTR_NOSYSTEM=1 GIT_ATTR_SOURCE=$EMPTYTREE \
        GIT_NO_REPLACE_OBJECTS=1 GIT_LITERAL_PATHSPECS=1 GIT_GRAFT_FILE=/dev/null/none git "${a[@]}" show "$s" --raw -z --patch "$@" ); }
same() { ran "$1" && [ -f "$W/logs/$1/show-$3" ] && canon "$2" "$3" > "$W/logs/$1/canon-$3" && cmp -s "$W/logs/$1/show-$3" "$W/logs/$1/canon-$3"; }   # ROW DIR SHA
samepath() { ran "$1" && [ -f "$W/logs/$1/pathspec" ] && canon "$2" "$3" -- ':(exclude)s.txt' > "$W/logs/$1/canon-pathspec" && cmp -s "$W/logs/$1/pathspec" "$W/logs/$1/canon-pathspec"; }
row() { local r=$1 t=$2 d=$3; shift 3; if "$@"; then ok "$r [$t] ($V) $d"; else bad "$r [$t] ($V) $d"; fi; }

# ---- E: one scan, a hostile but VALID caller environment; each pin is read from the stub's own environment
if want E; then
fx_basic e1; : > "$W/empty.cfg"; : > "$W/empty.shallow"
scan E1 "$D" GIT_CONFIG="$W/empty.cfg" GG_GIT_CONFIG=/x/gg GIT_EXTERNAL_DIFF=/usr/bin/true GIT_SHALLOW_FILE="$W/empty.shallow" GIT_DIR="$D/.git" GIT_COMMON_DIR="$D/.git" \
    GIT_OBJECT_DIRECTORY="$D/.git/objects" GIT_ALTERNATE_OBJECT_DIRECTORIES="$W/none" GIT_CONFIG_PARAMETERS="'color.ui=always'" GIT_CONFIG_COUNT=3 \
    GIT_CONFIG_KEY_0=core.pager GIT_CONFIG_VALUE_0=true GIT_CONFIG_KEY_1=core.editor GIT_CONFIG_VALUE_1=true GIT_CONFIG_KEY_2=core.hooksPath GIT_CONFIG_VALUE_2=/tmp \
    GIT_CONFIG_KEY_25=x.y GIT_CONFIG_VALUE_25=z
row E1-ran green-both "the scan with the hostile caller environment reaches the stub and refuses (S, a secret, is in the range)" found E1
for n in GIT_CONFIG GG_GIT_CONFIG GIT_EXTERNAL_DIFF GIT_SHALLOW_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_CONFIG_PARAMETERS GIT_CONFIG_KEY_25 GIT_CONFIG_VALUE_25; do
    t=red-on-r14; case $n in GG_GIT_CONFIG|GIT_CONFIG_PARAMETERS|GIT_CONFIG_KEY_25|GIT_CONFIG_VALUE_25) t=green-both ;; esac   # r14 already unset those (GG_GIT_CONFIG line; round 6 loop over KEY_n/VALUE_n)
    row "E-$n" $t "$n from the caller is not in ggshield's environment" absent E1 "$n"
done
row E-GIT_DIR green-both "GIT_DIR from the caller (the repo git hands the hook) is KEPT in ggshield's environment (round 16; r14 kept it too)" val E1 GIT_DIR "$D/.git"
row E-GIT_COMMON_DIR green-both "GIT_COMMON_DIR from the caller is KEPT in ggshield's environment (round 16)" val E1 GIT_COMMON_DIR "$D/.git"
row E-V-GIT_ATTR_NOSYSTEM red-on-r14 "GIT_ATTR_NOSYSTEM=1" val E1 GIT_ATTR_NOSYSTEM 1
row E-V-GIT_ATTR_SOURCE red-on-r14 "GIT_ATTR_SOURCE = the empty tree" val E1 GIT_ATTR_SOURCE $EMPTYTREE
row E-V-GIT_NO_REPLACE_OBJECTS green-both "GIT_NO_REPLACE_OBJECTS=1 (r14 had it)" val E1 GIT_NO_REPLACE_OBJECTS 1
row E-V-GIT_LITERAL_PATHSPECS red-on-r14 "GIT_LITERAL_PATHSPECS=1" val E1 GIT_LITERAL_PATHSPECS 1
row E-V-GIT_GRAFT_FILE red-on-r14 "GIT_GRAFT_FILE=/dev/null/none" val E1 GIT_GRAFT_FILE /dev/null/none
row E-COUNT red-on-r14 "GIT_CONFIG_COUNT=20" val E1 GIT_CONFIG_COUNT 20
row E-TABLE red-on-r14 "the 20 GIT_CONFIG_KEY_n/VALUE_n pairs are exactly the test's own table" tabeq E1
fi

# ---- K: effective value of each pinned setting under a hostile repo-local value (the stub runs git config --get in ggshield's environment)
if want K; then
fx_basic k1
HOST=("color.ui always" "color.diff always" "diff.noprefix true" "diff.mnemonicPrefix true" "diff.srcPrefix X/" "diff.dstPrefix Y/" "diff.relative true"
    "core.hooksPath /nonexistent-hooks" "log.showRoot false" "diff.renames copies" "format.pretty oneline" "log.showSignature true" "core.trustctime false" "core.checkStat minimal"
    "core.fsmonitor true" "core.commitGraph true" "i18n.logOutputEncoding UTF-16" "core.useReplaceRefs true")
for h in "${HOST[@]}"; do g -C "$D" config "${h%% *}" "${h#* }"; done
scan K1 "$D"
# core.attributesFile and core.bigFileThreshold get their own scans: on r14 the precheck refuses the push first (git then calls every file binary)
printf '*.txt -diff\n' > "$W/hostile.attr"
fx_basic k2; g -C "$D" config core.attributesFile "$W/hostile.attr"; scan K2 "$D"
fx_basic k3; g -C "$D" config core.bigFileThreshold 1; scan K3 "$D"
for p in "${PINS[@]}"; do k=${p%% *}; e=${p#* }; case $k in core.attributesFile) r=K2 ;; core.bigFileThreshold) r=K3 ;; *) r=K1 ;; esac
    t=red-on-r14; case $k in color.ui|color.diff) t=green-both ;; esac
    row "K-$k" $t "ggshield's git reads $k = $e though the repo says otherwise" cfg $r "$k" "$e"
done
fi

# ---- B: behaviour rows (the secret is found only when the pin holds)
if want B-ROOT; then fx_root b1; g -C "$D" config log.showRoot false; scan B-ROOT "$D"
    row B-ROOT red-on-r14 "log.showRoot=false in the repo does not hide a root commit's diff (the secret is found)" found B-ROOT; fi
if want B-COPY; then newrepo b2; printf 'FAKESECRET\nline\n' > "$D/orig.txt"; commit B; REM=$(g -C "$D" rev-parse HEAD); g -C "$D" push -q origin main
    printf 'FAKESECRET\nline\nmore\n' > "$D/orig.txt"; printf 'FAKESECRET\nline\n' > "$D/copy.txt"; commit C; LOC=$(g -C "$D" rev-parse HEAD)
    g -C "$D" config diff.renames copies; scan B-COPY "$D"
    row B-COPY red-on-r14 "diff.renames=copies in the repo does not hide a copied file's lines (the secret is found)" found B-COPY; fi
if want B-NOPREFIX; then fx_basic b3; g -C "$D" config diff.noprefix true; scan B-NOPREFIX "$D"
    row B-NOPREFIX red-on-r14 "diff.noprefix=true does not hide the +++ b/ header ggshield parses (found)" found B-NOPREFIX; fi
if want B-PRETTY; then fx_basic b4; g -C "$D" config format.pretty 'format:%H%n%ndiff --git a/x b/x%n--- a/x%n+++ b/x%n@@ -0,0 +1 @@%n+nothing'; scan B-PRETTY "$D"
    row B-PRETTY red-on-r14 "a repo format.pretty that prints a diff --git block: ggshield's git show equals the pinned one" same B-PRETTY "$D" "$LOC"; fi
if want B-RELATIVE; then fx_basic b5; mkdir "$D/sub"; g -C "$D" config diff.relative true; scan B-RELATIVE "$D/sub"
    row B-RELATIVE red-on-r14 "diff.relative=true, scan started in a subdirectory: the diff still lists every path (found)" found B-RELATIVE; fi
if want B-ATTRFILE; then fx_basic b6; printf '*.txt -diff\n' > "$W/b6.attr"; g -C "$D" config core.attributesFile "$W/b6.attr"; scan B-ATTRFILE "$D"
    row B-ATTRFILE red-on-r14 "a repo core.attributesFile with '*.txt -diff' does not hide the diff (found)" found B-ATTRFILE; fi
if want B-ATTR-TREE; then fx_basic b7; printf '*.txt -diff\n' > "$D/.gitattributes"; scan B-ATTR-TREE "$D"
    row B-ATTR-TREE red-on-r14 "the checkout's .gitattributes '*.txt -diff' does not hide the diff (found; GIT_ATTR_SOURCE = empty tree)" found B-ATTR-TREE; fi
if want B-BIG; then fx_basic b8; g -C "$D" config core.bigFileThreshold 1; scan B-BIG "$D"
    row B-BIG red-on-r14 "core.bigFileThreshold=1 does not make every file binary (found)" found B-BIG; fi
if want B-LITERAL; then fx_basic b9; echo clean > "$D/:(exclude)s.txt"; echo more >> "$D/b.txt"; echo FAKESECRET2 >> "$D/s.txt"; commit C2; LOC=$(g -C "$D" rev-parse HEAD); scan B-LITERAL "$D" R15PATHSPEC=':(exclude)s.txt'
    row B-LITERAL red-on-r14 "git show <sha> -- ':(exclude)s.txt' reads the pathspec literally (output equals the pinned one)" samepath B-LITERAL "$D" "$LOC"; fi
# S (the secret) is pushed, reachable from C by its real parent, and C removes it; the graft, the shallow file or the other GIT_DIR say C's parent is B, so the range lists C only
if want B-GRAFT-ENV; then fx_hide b10; printf '%s %s\n' "$LOC" "$REM" > "$W/b10.graft"; scan B-GRAFT-ENV "$D" GIT_GRAFT_FILE="$W/b10.graft"
    row B-GRAFT-ENV red-on-r14 "a caller's GIT_GRAFT_FILE (C's parent = B) does not drop S from the range (found)" found B-GRAFT-ENV; fi
if want B-GRAFT-FILE; then fx_hide b11; printf '%s %s\n' "$LOC" "$REM" > "$D/.git/info/grafts"; scan B-GRAFT-FILE "$D"
    row B-GRAFT-FILE red-on-r14 "the repo's own .git/info/grafts (C's parent = B) does not drop S from the range (found)" found B-GRAFT-FILE; fi
if want B-SHALLOW; then fx_hide b12; printf '%s\n' "$LOC" > "$W/b12.shallow"; scan B-SHALLOW "$D" GIT_SHALLOW_FILE="$W/b12.shallow"
    row B-SHALLOW red-on-r14 "a caller's GIT_SHALLOW_FILE (C shallow) does not cut S out of the range (found)" found B-SHALLOW; fi
if want B-GITDIR; then fx_basic b13; mkdir "$W/b13-else"
    scan B-GITDIR "$W/b13-else" GIT_DIR="$D/.git"
    row B-GITDIR green-both "a GIT_DIR naming the repo, scan started from an unrelated directory (git --git-dir=R push): the repo named by GIT_DIR is read (found; round 15 unset GIT_DIR and refused, round 16 keeps it; the decoy rows are in test-r16.sh)" found B-GITDIR; fi

# ---- X: diff.external refusal
if want X; then
fx_basic x1; g -C "$D" config diff.external /usr/bin/true; scan X1 "$D"
row X1 red-on-r14 "diff.external in the repo's config: push refused before ggshield, with the message" refused X1
fx_basic x2; printf '[diff]\n\texternal = /usr/bin/true\n' > "$W/x2.gl"; scan X2 "$D" GIT_CONFIG_GLOBAL="$W/x2.gl"
row X2 red-on-r14 "diff.external in the user's (global) config: refused" refused X2
fx_basic x3; g -C "$D" config diff.tool difftastic; scan X3 "$D"
row X3 green-both "control: no diff.external (diff.tool set): not refused, the scan runs and finds S" found X3
fi

guard && ok "GUARD-post ($V) real $BREW sha unchanged" || bad "GUARD-post ($V) real $BREW sha CHANGED"
echo "== $V: $pass PASS $fail FAIL"
[ "$fail" -eq 0 ]
