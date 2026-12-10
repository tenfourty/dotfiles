#!/bin/sh
# undo-user.sh -- reverse of apply-user.sh (non-sudo). Puts the three places back on the user-owned hooks folder and removes the
# git config hook. It edits the live files back (it does not overwrite them with the .bak-r7 copies, so later edits survive).
#   sh undo-user.sh [--prefix DIR] [--home DIR] [--no-launchctl] [--command-only] [--system-gits "GIT ..."] [--git-env NAME=VALUE]
# 5 Dec 2026 (d_01M92AS0AS5SMWCFEEJTW0ZC3K): both modes first take the forced scan command out again: the "forced-scan-command" block of
# ~/.zshenv is deleted, the launchd agent's command goes back to COUNT 1 / KEY_0 only (and launchd's KEY_1..4/VALUE_1..4 are unset).
# Round 2: the forced set is five keys (command, event, enabled, hook.pre-push.enabled besides core.hooksPath); the line break apply-user.sh
# added to a ~/.zshenv without a final newline is taken out again (when the file is exactly the backup plus that one newline).
# --command-only stops there and puts hook.ggscan.command BACK into ~/.gitconfig and each --system-gits system config (the state before
# 5 Dec): the folder and core.hooksPath stay on the root folder. Without it the script goes on to the full undo below.
# Round 27 (10 Dec 2026): apply-user.sh no longer leaves hook.ggscan.event in those files, so --command-only puts the EVENT back with the command:
# a file never holds one without the other (the event alone aborts a push to a file:// or path remote, runcove-0cn27.256.8).
# Round 10: --system-gits removes hook.ggscan from each listed git's own system config (see apply-user.sh); default none.
# Round 29 (10 Dec 2026): apply-user.sh adds `[include] path = /etc/gitconfig` to each of those system configs; the full undo and --command-only remove it
# (--etc-gitconfig FILE names another path, TEST ONLY; --command-only writes the keys into the file itself, so the include would only repeat them).
# Round 11: that removal is checked (exit 1 when the section is still there, or a missing git's system file still holds it).
set -u
PREFIX=/usr/local/libexec/ggshield-git-hooks
HOME_DIR=${HOME:-}
LAUNCHCTL=1
CMDONLY=0
SYSGITS=
GENV=
ETCGC=/etc/gitconfig
while [ $# -gt 0 ]; do
    case $1 in
    --prefix) PREFIX=$2; shift 2 ;;
    --home) HOME_DIR=$2; shift 2 ;;
    --no-launchctl) LAUNCHCTL=0; shift ;;
    --command-only) CMDONLY=1; shift ;;
    --system-gits) SYSGITS=$2; shift 2 ;;
    --git-env) GENV="$GENV $2"; shift 2 ;;
    --etc-gitconfig) ETCGC=$2; shift 2 ;;
    *) echo "undo-user.sh: unknown argument $1" >&2; exit 2 ;;
    esac
done
[ -n "$HOME_DIR" ] && [ -d "$HOME_DIR" ] || { echo "undo-user.sh: no home directory" >&2; exit 2; }
rm_include() { # GIT: remove the include of $ETCGC from that git's own system config (rc 5 = not there); a failure only warns
    env -u GIT_CONFIG_SYSTEM -u GIT_CONFIG_NOSYSTEM -u GIT_CONFIG_GLOBAL $GENV "$1" config --system --fixed-value --unset-all include.path "$ETCGC" 2>/dev/null; _rc=$?
    if [ "$_rc" -ne 0 ] && [ "$_rc" -ne 5 ]; then echo "undo-user.sh: WARNING: could not remove the include of $ETCGC from the system config of $1 (git config exit $_rc): $1 config --system --fixed-value --unset-all include.path $ETCGC" >&2; fi
}
OLD="$HOME_DIR/Library/Application Support/ggshield/git-hooks"
ZSHENV=$HOME_DIR/.zshenv; PLIST=$HOME_DIR/Library/LaunchAgents/dev.runcove.git-hookspath.plist; GITCONF=$HOME_DIR/.gitconfig

# 5 Dec 2026: the forced scan command out of zshenv and the agent (plain text edits, the reverse of apply-user.sh; a rerun changes nothing)
python3 -I - "$ZSHENV" "$PLIST" "$PREFIX" <<'PYEOF' || exit 1
import sys
zs, pl, prefix = sys.argv[1:4]
s = open(zs, encoding="utf-8").read()
b, e = "# BEGIN forced-scan-command", "# END forced-scan-command\n"
if b in s:
    i = s.index(b); j = s.index(e, i) + len(e)
    s = s[:i] + s[j:]
    # apply-user.sh adds a newline when ~/.zshenv had no final one: if what is left is exactly the pre-apply backup plus that newline, drop it
    try:
        bak = open(zs + ".bak-ggscan-forced-20261205", encoding="utf-8").read()
        if bak and not bak.endswith("\n") and s == bak + "\n":
            s = bak
    except OSError:
        pass
    open(zs, "w", encoding="utf-8").write(s)
p = open(pl, encoding="utf-8").read()
add = ('; /bin/launchctl setenv GIT_CONFIG_KEY_1 hook.ggscan.command; /bin/launchctl setenv GIT_CONFIG_VALUE_1 "%s/ggshield-prepush-scan"' % prefix
       + '; /bin/launchctl setenv GIT_CONFIG_KEY_2 hook.ggscan.event; /bin/launchctl setenv GIT_CONFIG_VALUE_2 pre-push'
       + '; /bin/launchctl setenv GIT_CONFIG_KEY_3 hook.ggscan.enabled; /bin/launchctl setenv GIT_CONFIG_VALUE_3 true'
       + '; /bin/launchctl setenv GIT_CONFIG_KEY_4 hook.pre-push.enabled; /bin/launchctl setenv GIT_CONFIG_VALUE_4 true')
if add in p:
    p = p.replace(add, "").replace("/bin/launchctl setenv GIT_CONFIG_COUNT 5;", "/bin/launchctl setenv GIT_CONFIG_COUNT 1;")
    open(pl, "w", encoding="utf-8").write(p)
PYEOF
if [ "$CMDONLY" -eq 1 ]; then
    CFAIL=0
    git config --file "$GITCONF" --replace-all hook.ggscan.event pre-push || exit 1
    git config --file "$GITCONF" --replace-all hook.ggscan.command "$PREFIX/ggshield-prepush-scan" || {
        echo "undo-user.sh: could not write hook.ggscan.command to $GITCONF; hook.ggscan.event is already written there and stays (an event alone aborts a push to a file:// or path remote): remove it with: git config --file $GITCONF --unset-all hook.ggscan.event, or run this again" >&2; exit 1; }
    for g in $SYSGITS; do
        [ -x "$g" ] || continue
        # round 30: the keys first, the include last, so a git is never left with neither (a failed write keeps the include)
        if env -u GIT_CONFIG_SYSTEM -u GIT_CONFIG_NOSYSTEM -u GIT_CONFIG_GLOBAL $GENV "$g" config --system --replace-all hook.ggscan.event pre-push &&
           env -u GIT_CONFIG_SYSTEM -u GIT_CONFIG_NOSYSTEM -u GIT_CONFIG_GLOBAL $GENV "$g" config --system --replace-all hook.ggscan.command "$PREFIX/ggshield-prepush-scan"; then
            rm_include "$g"
            echo "undo-user.sh: hook.ggscan.command and hook.ggscan.event put back in the system config of $g"
        else
            echo "undo-user.sh: could not put hook.ggscan.command back in the system config of $g (hook.ggscan.event may already be written there, alone: remove it with $g config --system --unset-all hook.ggscan.event, or run this again)" >&2; CFAIL=1
        fi
    done
    if [ "$LAUNCHCTL" -eq 1 ]; then
        cmd=$(plutil -extract ProgramArguments.2 raw -o - "$PLIST") && /bin/sh -c "$cmd" || echo "undo-user.sh: could not re-set the launchd variables (they apply at next login)" >&2
        for _n in 1 2 3 4; do /bin/launchctl unsetenv GIT_CONFIG_KEY_$_n; /bin/launchctl unsetenv GIT_CONFIG_VALUE_$_n; done
    fi
    [ "$CFAIL" -eq 0 ] || { echo "undo-user.sh: FAILED: a system git config does not hold hook.ggscan.command again (see above)" >&2; exit 1; }
    echo "undo-user.sh: done (--command-only: the scan command is back in the config files, no longer forced; folder unchanged)."
    exit 0
fi

python3 -I - "$ZSHENV" "$PLIST" "$PREFIX" "$OLD" <<'PYEOF' || exit 1
import sys
zs, pl, prefix, old = sys.argv[1:5]
s = open(zs, encoding="utf-8").read()
s = s.replace('_ggh="%s"' % prefix, '_ggh="$HOME/Library/Application Support/ggshield/git-hooks"')
lines = [l for l in s.split("\n") if not l.startswith(("# Round 7 (20 Nov 2026, d_01M7X64ATMXTZ9Y2J3C4Z2ABBZ)", "# ~/.local/share/ggshield-hooks-src); the scan itself is the git config hook"))]
open(zs, "w", encoding="utf-8").write("\n".join(lines))
p = open(pl, encoding="utf-8").read()
open(pl, "w", encoding="utf-8").write(p.replace(prefix, old))
PYEOF
git config --file "$GITCONF" core.hooksPath "$OLD" || exit 1
git config --file "$GITCONF" --remove-section hook.ggscan 2>/dev/null
# Round 11: removing the section is CHECKED. If hook.ggscan.command can still be read afterwards (a leftover gitconfig.lock, a file that is
# not writable), or the git is missing but its system file still holds the section, this script says so and exits 1 at the end (uninstall.sh
# then stops before it removes PREFIX, which that config still names). "removed" is printed only when the check confirms it.
SYSFAIL=0
for g in $SYSGITS; do
    if [ -x "$g" ]; then
        env -u GIT_CONFIG_SYSTEM -u GIT_CONFIG_NOSYSTEM -u GIT_CONFIG_GLOBAL $GENV "$g" config --system --remove-section hook.ggscan 2>/dev/null
        rm_include "$g"
        gerr=$(LC_ALL=C env -u GIT_CONFIG_SYSTEM -u GIT_CONFIG_NOSYSTEM -u GIT_CONFIG_GLOBAL $GENV "$g" config --system --get hook.ggscan.event 2>&1 >/dev/null); rc=$?   # round 3 (5 Dec 2026): the event is what the system file holds since round 8 (the command is forced by env), so it is the line that proves the section is gone
        case $gerr in *"unable to access"*) rc=99 ;; esac   # round 12: git says rc 1 for a file it cannot open; round 13: LC_ALL=C keeps that text English
        if [ "$rc" -eq 1 ]; then
            echo "undo-user.sh: hook.ggscan removed from the system config of $g (checked: hook.ggscan.event is gone)"
        elif [ "$rc" -eq 99 ]; then
            echo "undo-user.sh: the system config of $g could not be read (check rc 99: git cannot open the file, so it is not known whether hook.ggscan is still there). Fix the file's permissions, or remove the section by hand: $g config --system --remove-section hook.ggscan" >&2
            SYSFAIL=1
        else
            echo "undo-user.sh: hook.ggscan is STILL in the system config of $g (check rc $rc; a leftover gitconfig.lock next to it, or a file you cannot write?). Remove it by hand: $g config --system --remove-section hook.ggscan" >&2
            SYSFAIL=1
        fi
    else
        # the git is gone (brew uninstall git): Homebrew keeps its etc files, so look at the system file the git would have read (BIN/../etc/gitconfig)
        sf=$(dirname "$(dirname "$g")")/etc/gitconfig
        [ -e "$sf" ] || continue
        # Round 12 (measured): git exits 1 ("key not found", plus a warning) for a file it cannot open, so rc alone cannot tell "gone" from "unreadable"
        gerr=; if [ -r "$sf" ]; then gerr=$(LC_ALL=C env -u GIT_CONFIG_SYSTEM -u GIT_CONFIG_NOSYSTEM -u GIT_CONFIG_GLOBAL git config --file "$sf" --get-regexp '^hook[.]ggscan[.](command|event)$' 2>&1 >/dev/null); rc=$?; else rc=99; fi
        case $gerr in *"unable to access"*) rc=99 ;; esac
        if [ "$rc" -eq 1 ]; then :
        elif [ "$rc" -ne 0 ]; then
            echo "undo-user.sh: $g is missing and its system config $sf could not be read (check rc $rc; 99 = not readable by you, other = git failed on a broken file?). It may still hold hook.ggscan, so this is refused; fix the file or remove the section by hand: git config --file $sf --remove-section hook.ggscan" >&2
            SYSFAIL=1
        else
            echo "undo-user.sh: $g is missing but its system config $sf still holds hook.ggscan.command or hook.ggscan.event (check rc $rc); a git reinstalled there would fail every push. Remove the section by hand: git config --file $sf --remove-section hook.ggscan" >&2
            SYSFAIL=1
        fi
    fi
done
if [ "$LAUNCHCTL" -eq 1 ]; then
    cmd=$(plutil -extract ProgramArguments.2 raw -o - "$PLIST") && /bin/sh -c "$cmd" || echo "undo-user.sh: could not re-set the launchd variables (they apply at next login)" >&2
    for _n in 1 2 3 4; do /bin/launchctl unsetenv GIT_CONFIG_KEY_$_n; /bin/launchctl unsetenv GIT_CONFIG_VALUE_$_n; done
fi
[ "$SYSFAIL" -eq 0 ] || { echo "undo-user.sh: FAILED: hook.ggscan is still in a system git config, or one could not be read so that is not known; the folder $PREFIX may still be named there, so it must not be removed" >&2; exit 1; }
echo "undo-user.sh: done (zshenv, launchd agent and gitconfig point at $OLD again; hook.ggscan removed)."
