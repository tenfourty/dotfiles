#!/bin/bash
# test-pin.sh -- round 2 (5 Dec 2026, security finding 3): the scan finds ggshield and python3 in fixed folders, never on the caller's PATH.
#   bash test-pin.sh [WORKDIR]     WORKDIR must not exist yet. No root; nothing live is touched; the real ggshield is never started.
# Rows: PIN1  an attacker's ggshield and python3 first on PATH are never run (a pushed ref is a deletion, so no scan is needed, but the remote listing
#             still runs through python3); PIN2 the folders are the only place looked in: a ggshield that exists only on PATH refuses the push;
#             PIN3 a relative folder in the TEST COPY's folder line is ignored; PIN4 python3 missing from the folders refuses the push; PIN5 in the test
#             copy the stub in its folder IS used, though an attacker's ggshield is first on PATH (the suites' own mechanism works).
#             Round 3 (6 Dec 2026, security's ruling): the installed scan has NO override. PIN2-PIN5 run a TEST COPY (render-test-scan.sh) whose one
#             folder line is rewritten; PIN7 shows an exported GGSHIELD_TOOL_DIRS (naming an attacker's folder) changes nothing in the INSTALLED scan.
#             PIN6 the installed code has no `command -v ggshield|python3` and no bare `ggshield`/`python3` word left that starts a process.
SRC=$(cd "$(dirname "$0")" && pwd -P)
W=${1:?WORKDIR (must not exist yet)}
[ ! -e "$W" ] || { echo "$W exists; give a new folder" >&2; exit 2; }
mkdir -p "$W" || exit 2
pass=0; fail=0
ok() { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
SCAN=$SRC/files/ggshield-prepush-scan
. "$SRC/render-test-scan.sh"
tcopy() { # NAME TOOLDIRS : a test copy of the hook folder with the scan's folder line rewritten; sets SCANF to its scan
    render_hooks_copy "$SRC/files" "$W/hk-$1" "$2" || exit 2; SCANF=$W/hk-$1/ggshield-prepush-scan; }
SCANF=$SCAN
GITPATH=/opt/homebrew/bin:/usr/bin:/bin
# attacker folder: both tools log and exit 0
A=$W/attacker; mkdir -p "$A"
for t in ggshield python3; do printf '#!/bin/sh\necho "%s $*" >> "%s/ran"\nexit 0\n' "$t" "$W" > "$A/$t"; chmod 755 "$A/$t"; done
# a remote and a repository whose push deletes a branch
git init -q --bare "$W/remote.git" || exit 2
git init -q -b main "$W/repo" && ( cd "$W/repo" && git -c user.name=t -c user.email=t@t commit -q --allow-empty -m one && git remote add origin "$W/remote.git" && git push -q origin main ) || exit 2
Z=0000000000000000000000000000000000000000
LINE="(delete) $Z refs/heads/main $(git -C "$W/repo" rev-parse HEAD)"
scan() { # NAME [VAR=VAL...] : the scan with PATH = attacker folder first; output in $W/NAME.out, rc in RC
    n=$1; shift
    ( cd "$W/repo" && printf '%s\n' "$LINE" | env -i PATH="$A:$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 "$@" sh "$SCANF" origin "$W/remote.git" ) > "$W/$n.out" 2>&1 </dev/null
    RC=$?; }
ran() { [ -s "$W/ran" ]; }
# PIN1: no override (the installed behaviour). The real ggshield and python3 of this Mac are used if present; the attacker's are not.
rm -f "$W/ran"; scan PIN1; echo "$RC" > "$W/PIN1.rc"
if ! ran && { { [ "$RC" -eq 0 ] && grep -q 'is deleted, nothing to scan' "$W/PIN1.out"; } || { [ "$RC" -eq 1 ] && grep -q 'push is refused' "$W/PIN1.out"; }; }; then ok "PIN1 an attacker's ggshield and python3 first on PATH are not run (rc=$RC: $(tr '\n' ' ' < "$W/PIN1.out" | cut -c1-90))"
else bad "PIN1 attacker tool ran or the scan did not finish as expected (rc=$RC ran=$(ran && echo yes || echo no): $(tr '\n' ' ' < "$W/PIN1.out" | cut -c1-140))"; fi
# PIN2: the folders hold python3 but no ggshield (/usr/bin), the attacker's ggshield is on PATH: refused
rm -f "$W/ran"; tcopy PIN2 /usr/bin; scan PIN2
if ! ran && [ "$RC" -eq 1 ] && grep -q 'ggshield: not found in /usr/local/bin' "$W/PIN2.out"; then ok "PIN2 ggshield only on PATH (not in the folders): push refused, attacker not run"
else bad "PIN2 (rc=$RC ran=$(ran && echo yes || echo no): $(tr '\n' ' ' < "$W/PIN2.out" | cut -c1-140))"; fi
# PIN3: a relative folder in the test copy is ignored (the attacker's folder named relatively still does not count)
rm -f "$W/ran"; ( cd "$W" && mkdir -p rel && cp "$A/ggshield" "$A/python3" rel/ ) ; tcopy PIN3 rel; scan PIN3
if [ "$RC" -eq 1 ] && grep -q 'not found in /usr/local/bin' "$W/PIN3.out"; then ok "PIN3 a relative folder in the test copy is ignored: push refused"
else bad "PIN3 (rc=$RC: $(tr '\n' ' ' < "$W/PIN3.out" | cut -c1-140))"; fi
# PIN4: a folder with ggshield but no python3
mkdir -p "$W/gg-only"; cp "$A/ggshield" "$W/gg-only/ggshield"
rm -f "$W/ran"; tcopy PIN4 "$W/gg-only"; scan PIN4
if ! ran && [ "$RC" -eq 1 ] && grep -q 'python3 not found in /usr/local/bin or /usr/bin' "$W/PIN4.out"; then ok "PIN4 python3 missing from the folders: push refused, nothing ran"
else bad "PIN4 (rc=$RC ran=$(ran && echo yes || echo no): $(tr '\n' ' ' < "$W/PIN4.out" | cut -c1-140))"; fi
# PIN5: the test copy names a folder with working tools (a copy of this Mac's python3 is not needed: /usr/bin has one); the attacker is still first on PATH
mkdir -p "$W/good"; printf '#!/bin/sh\necho "good-ggshield $*" >> "%s/good-ran"\nexit 0\n' "$W" > "$W/good/ggshield"; chmod 755 "$W/good/ggshield"
rm -f "$W/ran" "$W/good-ran"; tcopy PIN5 "$W/good:/usr/bin"; scan PIN5
if ! ran && [ "$RC" -eq 0 ] && grep -q 'is deleted, nothing to scan' "$W/PIN5.out"; then ok "PIN5 in the test copy the scan runs from the named folders and the attacker's PATH entry is not run"
else bad "PIN5 (rc=$RC ran=$(ran && echo yes || echo no): $(tr '\n' ' ' < "$W/PIN5.out" | cut -c1-140))"; fi
# PIN6: no PATH lookup of the two tools is left in the code
if ! grep -v '^[[:space:]]*#' "$SCAN" | grep -Eq 'command -v (ggshield|python3)|(^|[^$_[:alnum:]/"-])python3 -I|-- ggshield '; then ok "PIN6 the scan has no PATH lookup of ggshield or python3 left"
else bad "PIN6 a PATH lookup is left: $(grep -v '^[[:space:]]*#' "$SCAN" | grep -En 'command -v (ggshield|python3)|python3 -I|-- ggshield ' | head -3)"; fi
# PIN7 (round 3, security's ruling): an exported GGSHIELD_TOOL_DIRS has NO effect on the installed scan. It names the attacker's folder (ggshield and python3
# that log and exit 0); the scan under test is the installed file itself, not a test copy. Same result as PIN1 (no override), and nothing of the attacker's ran.
SCANF=$SCAN; rm -f "$W/ran"; scan PIN7 GGSHIELD_TOOL_DIRS="$A:/usr/bin"; rc7=$RC
if ! ran && [ "$rc7" -eq "$(cat "$W/PIN1.rc")" ] && cmp -s "$W/PIN1.out" "$W/PIN7.out"; then ok "PIN7 an exported GGSHIELD_TOOL_DIRS naming an attacker's folder has no effect on the installed scan (rc=$rc7, same output as PIN1, nothing ran)"
else bad "PIN7 the installed scan honoured GGSHIELD_TOOL_DIRS (rc=$rc7 ran=$(ran && echo yes || echo no): $(tr '\n' ' ' < "$W/PIN7.out" | cut -c1-140))"; fi
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
