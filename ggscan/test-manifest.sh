#!/bin/bash
# test-manifest.sh -- tests install.sh's manifest check against a scratch prefix. No sudo, nothing live is touched.
#   bash test-manifest.sh [WORKDIR]        (default /private/tmp/qd-scratch/prepush-r10/manifest-test)
#   ONLY="clean refuse regen" runs sections (round 17: each of clean and regen is a full install, about 4 minutes; use a fresh WORKDIR per run)
# Each case copies this folder to WORKDIR/<case>, breaks one thing there, and runs that copy's install.sh --prefix WORKDIR/<case>/p/ggshield-git-hooks.
set -u
SRC=$(cd "$(dirname "$0")" && pwd -P)
W=${1:-/private/tmp/qd-scratch/prepush-r10/manifest-test}
[ "$(id -u)" -ne 0 ] || { echo "run as the user, not root" >&2; exit 2; }
rm -rf "$W"; mkdir -p "$W" || exit 2
# round 3: a fake home built from the r6-shaped fixtures (fixtures-r6/), not the live ~ (the live files are not r6-shaped any more, so apply-user.sh
# refused them: "holds neither the old nor the new folder path"). install.sh reads $HOME/.zshenv and the launchd plist to render the new config.
IN=$W/inputs; sh "$SRC/fixtures-r6/make-inputs.sh" "$IN" || exit 2
FH=$W/home; mkdir -p "$FH/Library/LaunchAgents"
cp -p "$IN/zshenv.orig" "$FH/.zshenv"; cp -p "$IN/gitconfig.orig" "$FH/.gitconfig"; sed "s|$IN/fakehome|$FH|g" "$IN/plist.orig" > "$FH/Library/LaunchAgents/dev.runcove.git-hookspath.plist"
pass=0; fail=0
ONLY=${ONLY:-}
want() { [ -z "$ONLY" ] || case " $ONLY " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }
ok() { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
setup() { # CASE : fresh copy in $C, prefix $P
    C=$W/$1; P=$C/p/ggshield-git-hooks; mkdir -p "$C/p"
    cp -Rp "$SRC/files" "$SRC/install.sh" "$SRC/apply-user.sh" "$SRC/uninstall.sh" "$SRC/undo-user.sh" "$SRC/make-manifest.sh" "$SRC/r6" "$C/" || exit 2
}
run() { OUT=$(HOME="$FH" timeout 600 sh "$C/install.sh" --prefix "$P" </dev/null 2>&1); RC=$?; }
refused() { # CASE EXPECTED-TEXT : exit 1, message names the problem, nothing staged, nothing installed
    [ "$RC" -eq 1 ] && printf '%s' "$OUT" | grep -q "does not match the manifest" && printf '%s' "$OUT" | grep -q -- "$2" &&
        [ ! -e "$P" ] && [ -z "$(ls -A "$C/p")" ] && ! printf '%s' "$OUT" | grep -q '== tests against' && ok "$1" || { bad "$1 (rc=$RC)"; printf '%s\n' "$OUT" | tail -8; }
}

if want clean; then
# 1. clean install passes: both test runs inside the installer, then the hookchain test again by hand on the installed folder
setup clean; run
if [ "$RC" -eq 0 ] && printf '%s' "$OUT" | grep -q 'the staged folder: 162 PASS, 0 FAIL' && printf '%s' "$OUT" | grep -q 'the installed folder: 162 PASS, 0 FAIL'; then ok "clean install (162 PASS staged, 162 PASS installed)"
else bad "clean install (rc=$RC)"; printf '%s\n' "$OUT" | tail -15; fi
# same guard file the installer hands the test (rendered from the live config, read only, pointed at the installed scratch folder)
mkdir "$C/g" && HOME="$FH" sh "$C/apply-user.sh" --prefix "$P" --render "$C/g" >/dev/null 2>&1 && sed "s|^_ggh=.*|_ggh=\"$(cd "$P" && pwd -P)\"|" "$C/g/zshenv-guard.r7" > "$C/g/guard"
HT=$(env PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin ZSHENV_GUARD="$C/g/guard" timeout 600 "$P/ggshield-hookchain-test.sh" "$P" </dev/null 2>&1); hrc=$?
echo "     hookchain test on the installed scratch folder: $(printf '%s\n' "$HT" | grep -c '^PASS') PASS, $(printf '%s\n' "$HT" | grep -c '^FAIL') FAIL (exit $hrc)"
[ "$hrc" -eq 0 ] && [ "$(printf '%s\n' "$HT" | grep -c '^PASS')" -eq 162 ] && [ "$(printf '%s\n' "$HT" | grep -c '^FAIL')" -eq 0 ] && ok "hookchain test on the installed folder: 162 PASS" || bad "hookchain test on the installed folder"

# round 3: the root pin. install.sh writes ggshield-pinned-manifest from its own manifest (0644), lists the drift script beside the hooks, and
# the drift script (--test, against the installed scratch folder and that pin) is clean; a changed pin file or a changed script is not.
[ -f "$P/ggshield-pinned-manifest" ] && [ ! -L "$P/ggshield-pinned-manifest" ] && cmp -s "$P/ggshield-pinned-manifest" "$SRC/drift/pinned-manifest" && [ "$(stat -f %Lp "$P/ggshield-pinned-manifest")" = 644 ] && ok "round 3: the installed folder holds ggshield-pinned-manifest (0644), equal to the manifest's f and l lines" || bad "round 3: the pin file"
[ -f "$P/ggshield-hooks-drift.sh" ] && cmp -s "$P/ggshield-hooks-drift.sh" "$SRC/files/ggshield-hooks-drift.sh" && ok "round 3: the installed folder holds the drift script, equal to files/" || bad "round 3: the drift script is installed"
mkdir -p "$C/ds/state" "$C/ds/home" "$C/ds/bin"; printf '#!/bin/sh\nexit 0\n' > "$C/ds/bin/qd"; chmod 755 "$C/ds/bin/qd"
dstest() { # prints the exit code of the installed drift script in test mode, forced values read from nothing (launchd COUNT unset: its own findings are expected; only the refusal and the folder check matter here)
    (cd / && GGDRIFT_ROOT="$P" GGDRIFT_MANIFEST="$P/ggshield-pinned-manifest" GGDRIFT_STATE="$C/ds/state" GGDRIFT_QD="$C/ds/bin/qd" GGDRIFT_PLIST="$C/ds/home/p" GGDRIFT_HOME="$C/ds/home" /usr/bin/timeout 300 sh "$1" --test </dev/null > "$C/ds/out" 2>&1; echo $?); }
rc=$(dstest "$P/ggshield-hooks-drift.sh"); [ "$rc" != 3 ] && ! grep -q 'REFUSED' "$C/ds/out" && ! grep -Eq 'sha-256 is|not in the pin|missing|ggshield-pinned-manifest' "$C/ds/out" && ok "round 3: the installed script passes its self-check against the installed pin and the folder check finds no difference (rc $rc: only the launchd and zsh rows, which need the real config, have findings)" || { bad "round 3: installed drift script (rc=$rc)"; head -5 "$C/ds/out"; }
cp -p "$P/ggshield-hooks-drift.sh" "$C/ds/changed.sh"; echo '# x' >> "$C/ds/changed.sh"; rc=$(dstest "$C/ds/changed.sh"); [ "$rc" = 3 ] && grep -q 'REFUSED to run: this script' "$C/ds/out" && ok "round 3: a changed copy of the script refuses (rc 3)" || bad "round 3: a changed copy of the script (rc=$rc)"
cp -p "$P/ggshield-pinned-manifest" "$C/ds/pin.keep"; sed 's/^f [0-9a-f]* \(.\) ggshield-hooks-drift.sh$/f 1111111111111111111111111111111111111111111111111111111111111111 \1 ggshield-hooks-drift.sh/' "$C/ds/pin.keep" > "$C/ds/pin.bad"
rc=$(cd / && GGDRIFT_ROOT="$P" GGDRIFT_MANIFEST="$C/ds/pin.bad" GGDRIFT_STATE="$C/ds/state" GGDRIFT_QD="$C/ds/bin/qd" GGDRIFT_PLIST="$C/ds/home/p" GGDRIFT_HOME="$C/ds/home" /usr/bin/timeout 300 sh "$P/ggshield-hooks-drift.sh" --test </dev/null > "$C/ds/out" 2>&1; echo $?); [ "$rc" = 3 ] && grep -q 'the root-owned pin says 1111' "$C/ds/out" && ok "round 3: a pin naming another hash for the script refuses (rc 3)" || bad "round 3: a wrong pin (rc=$rc)"

fi
if want refuse; then
# 2. a tampered file
setup tamper; echo 'echo pwned' >> "$C/files/pre-push"; run; refused "tampered files/pre-push refused before staging" "content differs: pre-push"
# 3. an extra file (and a hidden one)
setup extra; echo x > "$C/files/evil"; run; refused "extra file refused" "extra entry: evil"
setup extra-hidden; echo x > "$C/files/.evil"; run; refused "extra hidden file refused" "extra entry: .evil"
# 4. a changed symlink target
setup link; ln -sf ggshield-prepush-scan "$C/files/commit-msg"; run; refused "changed symlink target refused" "link target differs: commit-msg"
# 5. a tampered apply-user.sh
setup apply; echo 'echo pwned' >> "$C/apply-user.sh"; run; refused "tampered apply-user.sh refused" "apply-user.sh does not match"
# also refused: a missing file, a file replaced by a symlink, a flipped exec bit
setup missing; rm "$C/files/update"; run; refused "missing symlink refused" "missing or not a symlink: update"
setup swaplink; rm "$C/files/pre-push"; ln -s ggshield-hookchain "$C/files/pre-push"; run; refused "file replaced by a symlink refused" "pre-push"
setup mode; chmod 600 "$C/files/pre-push"; run; refused "flipped executable bit refused" "executable bit differs: pre-push"

fi
if want regen; then
# 6. make-manifest.sh: after a deliberate hook change it regenerates, and the install then passes the manifest step
setup regen; echo '# note' >> "$C/files/ggshield-hookchain.sh"; run; refused "(before regenerating) changed hook file refused" "content differs: ggshield-hookchain.sh"
sh "$C/make-manifest.sh" </dev/null >/dev/null 2>&1; run
printf '%s' "$OUT" | grep -q '== tests against the staged folder' && ok "after make-manifest.sh the changed tree passes the manifest step" || { bad "after make-manifest.sh"; printf '%s\n' "$OUT" | tail -8; }
fi

echo "== $pass PASS, $fail FAIL"
[ "$fail" -eq 0 ]
