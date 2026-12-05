#!/bin/sh
# test-zshenv-block-same.sh -- the forced-scan-command block that apply-user.sh appends to ~/.zshenv must be the block in the dotfiles'
# dot_zshenv, byte for byte once __PREFIX__ is read as the folder. Round 2 (5 Dec 2026, security finding 1): it was not, and the old one
# failed test-zshenv-scrubbed.sh 9 times in 15. Two rows:
#   BLK1  the two blocks are identical (apply-user.sh's, with __PREFIX__ replaced by the real folder, against dot_zshenv's)
#   BLK2  test-zshenv-scrubbed.sh passes 15/15 against the whole zshenv apply-user.sh renders on a fake home (--render: the guard above plus the block it appends)
# Needs /usr/local/libexec/ggshield-git-hooks/ggshield-prepush-scan for BLK2 (SKIP otherwise). No root; nothing live is touched.
#   sh test-zshenv-block-same.sh [WORKDIR]     WORKDIR must not exist yet (default: a new mktemp folder, removed at the end)
SRC=$(cd "$(dirname "$0")" && pwd -P)
Z=$SRC/../dot_zshenv
R=/usr/local/libexec/ggshield-git-hooks
if [ -n "${1:-}" ]; then W=$1; [ ! -e "$W" ] || { echo "$W exists" >&2; exit 2; }; mkdir -p "$W" || exit 2; else W=$(mktemp -d /tmp/zshenv-block.XXXXXX) || exit 2; trap 'rm -r -f "$W"' EXIT; fi
ok=0; bad=0
blk() { awk '/^# BEGIN forced-scan-command/ {p=1} p {print} /^# END forced-scan-command$/ {p=0}' "$1"; }
# apply-user.sh's copy sits in a quoted heredoc: take the lines between its BEGIN (after the ZEOF opener) and END
awk "/<<'ZEOF'/ {h=1; next} h && /^# BEGIN forced-scan-command/ {p=1} p {print} p && /^# END forced-scan-command\$/ {exit}" "$SRC/apply-user.sh" | sed "s|__PREFIX__|$R|" > "$W/apply.blk"
blk "$Z" > "$W/dot.blk"
if [ -s "$W/dot.blk" ] && cmp -s "$W/apply.blk" "$W/dot.blk"; then ok=$((ok+1)); echo "PASS BLK1 apply-user.sh's zshenv block is dot_zshenv's block ($(wc -l < "$W/dot.blk" | tr -d ' ') lines)"
else bad=$((bad+1)); echo "FAIL BLK1 the blocks differ (or one is empty):"; diff "$W/apply.blk" "$W/dot.blk" | head -10; fi
# BLK2: a .zshenv that holds nothing but what apply-user.sh appends
if [ -x "$R/ggshield-prepush-scan" ]; then
    H=$W/home; mkdir -p "$H/Library/LaunchAgents"
    printf '# a user zshenv\nexport PATH=/usr/bin:/bin\n' > "$H/.zshenv"
    # a plist in the round-1 shape and a gitconfig, as apply-user.sh expects (only the zshenv block is looked at here)
    sh "$SRC/fixtures-r6/make-inputs.sh" "$W/in" >/dev/null 2>&1 && cp -p "$W/in/zshenv.orig" "$H/.zshenv" && cp -p "$W/in/gitconfig.orig" "$H/.gitconfig" &&
        sed "s|$W/in/fakehome|$H|g" "$W/in/plist.orig" > "$H/Library/LaunchAgents/dev.runcove.git-hookspath.plist"
    sh "$SRC/apply-user.sh" --prefix "$R" --home "$H" --render "$W/out" >"$W/apply.log" 2>&1
    if [ -f "$W/out/zshenv.r7" ] && grep -q '^# BEGIN forced-scan-command' "$W/out/zshenv.r7"; then
        cp "$W/out/zshenv.r7" "$W/rendered.zshenv"
        res=$(sh "$SRC/test-zshenv-scrubbed.sh" "$W/rendered.zshenv" 2>&1 </dev/null); echo "$res" | tail -3
        p=$(printf '%s\n' "$res" | grep -c '^PASS'); f=$(printf '%s\n' "$res" | grep -c '^FAIL')
        if [ "$f" -eq 0 ] && [ "$p" -eq 15 ]; then ok=$((ok+1)); echo "PASS BLK2 test-zshenv-scrubbed.sh: 15/15 against the zshenv apply-user.sh renders (its guard plus the block it appends)"
        else bad=$((bad+1)); echo "FAIL BLK2 test-zshenv-scrubbed.sh against the rendered zshenv: $p pass, $f fail"; fi
    else bad=$((bad+1)); echo "FAIL BLK2 apply-user.sh --render produced no block: $(tr '\n' ' ' < "$W/apply.log" | cut -c1-200)"; fi
else echo "SKIP BLK2 $R/ggshield-prepush-scan is not executable here"; fi
echo "$ok passed, $bad failed"
[ "$bad" -eq 0 ]
