#!/bin/sh
# apply-user.sh -- NON-sudo half of the round-7 install (20 Nov 2026; d_01M7X64ATMXTZ9Y2J3C4Z2ABBZ and d_01M7X64FDKQ1Z28H81ZH9FNB4C).
# Points the user's own config at the root-owned hooks folder and adds the git config hook:
#   ~/.zshenv                                  the forced folder (_ggh=) becomes PREFIX
#   ~/Library/LaunchAgents/dev.runcove.git-hookspath.plist   same, then the three launchd variables are re-set now
#   ~/.gitconfig                               core.hooksPath = PREFIX (round 27: no hook.ggscan.event and no hook.ggscan.command)
# 5 Dec 2026 (d_01M92AS0AS5SMWCFEEJTW0ZC3K): hook.ggscan.command is no longer written to any config file. It is FORCED, next to
# core.hooksPath, in the GIT_CONFIG_COUNT/KEY_n/VALUE_n environment. Round 2 (same day, security's blocker): COUNT=5, so that no config
# file (a repo's .git/config included) can switch the scan off either: KEY_0 core.hooksPath, KEY_1 hook.ggscan.command =
# PREFIX/ggshield-prepush-scan, KEY_2 hook.ggscan.event = pre-push, KEY_3 hook.ggscan.enabled = true, KEY_4 hook.pre-push.enabled = true.
# The ~/.zshenv block "forced-scan-command" is appended when missing, the launchd agent's command is rewritten to set all five pairs,
# and any hook.ggscan.command is REMOVED from ~/.gitconfig and from each --system-gits system config.
# A zshenv in the 3 Dec form (_ggr= fallback block, from the dotfiles) is kept as it is; the old _ggh="..." swap runs only on the older form.
# Each live file is first copied to <file>.bak-r7 (only if no .bak-r7 exists, so a rerun keeps the original) and, since 5 Dec 2026, to
# <file>.bak-ggscan-forced-20261205 (the state before the forced command; same only-if-absent rule; also each system git config). Idempotent.
# install.sh runs this as the invoking user after the root part has installed and tested the folder. Run alone (no sudo):
#   sh apply-user.sh [--prefix DIR] [--home DIR] [--no-launchctl] [--render OUTDIR] [--system-gits "GIT ..."] [--git-env NAME=VALUE]
# Round 27 (10 Dec 2026, runcove-0cn27.256.8): hook.ggscan.event is no longer written to ~/.gitconfig or to a system git config either, and an
# earlier install's copy is removed. WHY neither and not both: a user-owned file must not name the scan command (5 Dec; the drift check
# alarms on it), so "both" is not allowed there; and the event alone is worse than nothing: git's local transport strips GIT_CONFIG_* from the
# receive-pack it starts, which then reads the file's event with no command and aborts ("hook.ggscan.command must be configured or
# hook.ggscan.event must be removed"), so a push to a file:// or path remote failed after the scan had passed. The event is still forced
# in the environment (KEY_2), which is where it is needed; the drift check already accepts a ~/.gitconfig without it (round 9).
# Round 29 (10 Dec 2026, security's blocker on round 27): a Homebrew git with NO forced environment (bash, cron, env -i, an app started before the
# launchd agent) read neither key from its own system config and so ran no config hook at all: a push with 0 scans, rc 0 (git 2.56 and later used to refuse).
# Each --system-gits system config now gets `[include] path = /etc/gitconfig` (--etc-gitconfig FILE replaces that path, TEST ONLY). /etc/gitconfig is
# root-owned and holds BOTH keys (install.sh step 6b), so that git reads event and command with no env, no user-owned file names the command, and the
# receive-pack a local-transport push starts sees both keys (round 27's abort stays fixed). Idempotent (added once); undo-user.sh removes it.
# Round 30 (10 Dec 2026, security's FIX_THEN_SHIP on round 29): the post-check also WARNS when ~/.gitconfig or a listed git's system config sets hook.ggscan.enabled=false or any
# hook.pre-push.* key (a Homebrew git 2.56 honours hook.pre-push.enabled=false, Apple Git 2.54 ignores the event-level key: measured 10 Dec 2026). The forced environment pins both to true;
# with NO forced environment nothing can pin them against a repo's own .git/config (named limit, runcove-0cn27.256).
# Round 10 (security's ruling A): --system-gits lists fixed-path gits (install.sh passes "/opt/homebrew/bin/git /usr/local/bin/git");
# for each one that exists, hook.ggscan.event and hook.ggscan.command are both removed AS THE USER from that git's own system config
# (git config --system; Homebrew git reads /opt/homebrew/etc/gitconfig, never /etc/gitconfig, and the user owns it; round 27: the event too).
# Then env -i PATH=/usr/bin:/bin HOME=/nonexistent GIT config --show-origin --get-all hook.ggscan.command (and .event) must find NO file copy,
# and the same git with the forced entries in its environment must find exactly one, with origin "command line:":
# a WARNING if not (never a refusal). Default: no git is touched (so tests and render runs cannot write a real system config).
# --git-env (repeatable, TEST ONLY) adds NAME=VALUE (e.g. GIT_CONFIG_SYSTEM=<scratch file>) to the write and the check.
# --render OUTDIR writes the NEW versions of the three files into OUTDIR (zshenv.r7, git-hookspath.plist.r7, gitconfig.r7, and
# zshenv-guard.r7, the guard block alone) and changes nothing live. undo-user.sh is the reverse.
# Notes (round 3, 5 Dec 2026):
#   - A launchd plist in the round-1 shape (GIT_CONFIG_COUNT 2) is REFUSED, not upgraded: the script only adds the forced scan command to a plist with COUNT 1 and one VALUE_0 naming the folder
#     (see the sys.exit "is not in a form this script can add the forced scan command to"). Put the agent back to the COUNT 1 shape first, or write the COUNT 5 plist by hand.
#   - Apple's git (2.54.0 Apple Git-157, /usr/bin/git) honours hook.<name>.enabled=false but IGNORES hook.<event>.enabled (measured 5 Dec 2026: hook.pre-push.enabled=false still ran the config hook), so the
#     forced hook.pre-push.enabled=true entry is a guard for other gits (Homebrew) only; the drift script still requires it.
set -u
PREFIX=/usr/local/libexec/ggshield-git-hooks
HOME_DIR=${HOME:-}
LAUNCHCTL=1
RENDER=
SYSGITS=
GENV=
ETCGC=/etc/gitconfig
while [ $# -gt 0 ]; do
    case $1 in
    --prefix) PREFIX=$2; shift 2 ;;
    --home) HOME_DIR=$2; shift 2 ;;
    --no-launchctl) LAUNCHCTL=0; shift ;;
    --render) RENDER=$2; LAUNCHCTL=0; shift 2 ;;
    --system-gits) SYSGITS=$2; shift 2 ;;
    --git-env) GENV="$GENV $2"; shift 2 ;;
    --etc-gitconfig) ETCGC=$2; shift 2 ;;
    *) echo "apply-user.sh: unknown argument $1" >&2; exit 2 ;;
    esac
done
[ -n "$HOME_DIR" ] && [ -d "$HOME_DIR" ] || { echo "apply-user.sh: no home directory ($HOME_DIR)" >&2; exit 2; }
case $PREFIX in /*) ;; *) echo "apply-user.sh: --prefix must be absolute" >&2; exit 2 ;; esac
case $PREFIX in *[!A-Za-z0-9._/-]*) echo "apply-user.sh: --prefix may hold only letters, digits and . _ / -" >&2; exit 2 ;; esac
case $ETCGC in /*) ;; *) echo "apply-user.sh: --etc-gitconfig must be absolute" >&2; exit 2 ;; esac
OLD="$HOME_DIR/Library/Application Support/ggshield/git-hooks"
PLIST_NAME=dev.runcove.git-hookspath.plist

if [ -n "$RENDER" ]; then
    mkdir -p "$RENDER" || exit 2
    ZSHENV=$RENDER/zshenv.r7; PLIST=$RENDER/git-hookspath.plist.r7; GITCONF=$RENDER/gitconfig.r7
    cp -p "$HOME_DIR/.zshenv" "$ZSHENV" && cp -p "$HOME_DIR/Library/LaunchAgents/$PLIST_NAME" "$PLIST" &&
        cp -p "$HOME_DIR/.gitconfig" "$GITCONF" || { echo "apply-user.sh: a live file is missing" >&2; exit 2; }
else
    ZSHENV=$HOME_DIR/.zshenv; PLIST=$HOME_DIR/Library/LaunchAgents/$PLIST_NAME; GITCONF=$HOME_DIR/.gitconfig
    for f in "$ZSHENV" "$PLIST" "$GITCONF"; do
        [ -f "$f" ] || { echo "apply-user.sh: $f is missing" >&2; exit 2; }
        [ -e "$f.bak-r7" ] || cp -p "$f" "$f.bak-r7" || { echo "apply-user.sh: cannot back up $f" >&2; exit 2; }
        [ -e "$f.bak-ggscan-forced-20261205" ] || cp -p "$f" "$f.bak-ggscan-forced-20261205" || { echo "apply-user.sh: cannot back up $f" >&2; exit 2; }
    done
fi

# exact-string replace of OLDSTR by NEWSTR in FILE; fine when NEWSTR is already there; fails when neither is
swap() { # FILE OLDSTR NEWSTR
    python3 -I - "$1" "$2" "$3" <<'PYEOF'
import sys
f, old, new = sys.argv[1:4]
s = open(f, encoding="utf-8").read()
if old in s:
    open(f, "w", encoding="utf-8").write(s.replace(old, new))
elif new in s:
    pass
else:
    sys.exit("apply-user.sh: %s holds neither the old nor the new folder path" % f)
PYEOF
}

# the old _ggh="..." form only; the 3 Dec form (_ggr= / _ggu= fallback block) already names the root folder and stays as it is
grep -q '^_ggr=' "$ZSHENV" || swap "$ZSHENV" "_ggh=\"\$HOME/Library/Application Support/ggshield/git-hooks\"" "_ggh=\"$PREFIX\"" || exit 1
# a comment line, once
grep -q '^_ggr=' "$ZSHENV" || grep -q 'Round 7 (20 Nov 2026)' "$ZSHENV" || python3 -I - "$ZSHENV" <<'PYEOF' || exit 1
import sys
f = sys.argv[1]
s = open(f, encoding="utf-8").read()
mark = '_ggh="'
i = s.index(mark)
note = ("# Round 7 (20 Nov 2026, d_01M7X64ATMXTZ9Y2J3C4Z2ABBZ): the hooks folder is root-owned (changed only by the sudo install script in\n"
        "# ~/.local/share/ggshield-hooks-src); the scan itself is the git config hook hook.ggscan in ~/.gitconfig. Undo: undo-user.sh there.\n")
open(f, "w", encoding="utf-8").write(s[:i] + note + s[i:])
PYEOF
swap "$PLIST" "$OLD" "$PREFIX" || exit 1
# the forced scan command (5 Dec 2026; four entries since round 2): the agent sets COUNT 5 with KEY_1..4 / VALUE_1..4 as well. Plain text
# edits of the 3 Dec agent command, so a rerun changes nothing and the result is byte-for-byte what the dotfiles template renders when the
# root scan script exists.
python3 -I - "$PLIST" "$PREFIX" <<'PYEOF' || exit 1
import sys
f, prefix = sys.argv[1:3]
s = open(f, encoding="utf-8").read()
if "GIT_CONFIG_KEY_4 hook.pre-push.enabled" not in s:
    a = "/bin/launchctl setenv GIT_CONFIG_COUNT 1;"
    t = '/bin/launchctl setenv GIT_CONFIG_VALUE_0 "%s"' % prefix
    if s.count(a) != 1 or s.count(t) != 1:
        sys.exit("apply-user.sh: %s is not in a form this script can add the forced scan command to (expected one COUNT 1 and one VALUE_0 naming %s)" % (f, prefix))
    s = s.replace(a, "/bin/launchctl setenv GIT_CONFIG_COUNT 5;")
    s = s.replace(t, t + '; /bin/launchctl setenv GIT_CONFIG_KEY_1 hook.ggscan.command; /bin/launchctl setenv GIT_CONFIG_VALUE_1 "%s/ggshield-prepush-scan"' % prefix
        + '; /bin/launchctl setenv GIT_CONFIG_KEY_2 hook.ggscan.event; /bin/launchctl setenv GIT_CONFIG_VALUE_2 pre-push'
        + '; /bin/launchctl setenv GIT_CONFIG_KEY_3 hook.ggscan.enabled; /bin/launchctl setenv GIT_CONFIG_VALUE_3 true'
        + '; /bin/launchctl setenv GIT_CONFIG_KEY_4 hook.pre-push.enabled; /bin/launchctl setenv GIT_CONFIG_VALUE_4 true')
    open(f, "w", encoding="utf-8").write(s)
PYEOF
if command -v plutil >/dev/null 2>&1; then plutil -lint "$PLIST" >/dev/null || { echo "apply-user.sh: $PLIST does not lint" >&2; exit 1; }; fi
# the same pair in ~/.zshenv, as its own marked block at the end (the dotfiles' dot_zshenv carries the same block with the folder written out where this has __PREFIX__; test-zshenv-block-same.sh fails if the two differ)
if ! grep -q '^# BEGIN forced-scan-command' "$ZSHENV"; then
    [ -z "$(tail -c 1 "$ZSHENV")" ] || echo >> "$ZSHENV"
    # $PREFIX goes through sed's replacement text: escape \, | (the delimiter) and & (the validation above already limits it to [A-Za-z0-9._/-])
    pe=$(printf '%s' "$PREFIX" | sed 's/[\\|&]/\\&/g')
    sed "s|__PREFIX__|$pe|" >> "$ZSHENV" <<'ZEOF' || { echo "apply-user.sh: cannot write the forced-scan-command block" >&2; exit 1; }
# BEGIN forced-scan-command (5 Dec 2026, d_01M92AS0AS5SMWCFEEJTW0ZC3K; round 2: four entries)
# Four hook entries join core.hooksPath in the forced list, so no config file (the user's or a repo's own .git/config) can point the push
# scan elsewhere or switch it off: hook.ggscan.command (the scan script), hook.ggscan.event=pre-push, hook.ggscan.enabled=true and
# hook.pre-push.enabled=true (git reads GIT_CONFIG_* after every file, so these win; an empty event= or enabled=false in a file is outvoted).
# Forced only while the root scan script is executable: with the user-folder fallback its own pre-push runs the scan, and with neither
# folder hook.noscanner refuses every push. Same shape as the loop above, once per entry: a launchd-set entry is kept, a scrubbed KEY_i (at the entry's launchd index, or anywhere for the unique scan path)
# whose VALUE_i is the scan path is repaired, else the entry is APPENDED at index COUNT.
# Round 35 (24 Dec 2026): git takes the LAST entry for a key, so an inherited one after ours outvoted it. Every inherited hook.ggscan.* or
# hook.pre-push.enabled entry (any letter case) that is not exactly ours is made inert first, and one of ours that sits before an include
# (whose file can set the same keys) does not count: it is appended again after it.
# Undo: `sh undo-user.sh --command-only` in ~/.local/share/ggshield-hooks-src, or revert the dotfiles commit and chezmoi apply.
_ggp="__PREFIX__/ggshield-prepush-scan"
if [ -x "$_ggp" ]; then
  _ggn=${GIT_CONFIG_COUNT:-0}
  case $_ggn in '' | *[!0-9]* | ?????* | 0?*) _ggn=0 ;; esac
  _ggi=0
  while [ "$_ggi" -lt "$_ggn" ]; do
    eval "_ggk=\${GIT_CONFIG_KEY_$_ggi-} _ggv=\${GIT_CONFIG_VALUE_$_ggi-}"
    case $_ggk in [Hh][Oo][Oo][Kk].ggscan.* | [Hh][Oo][Oo][Kk].pre-push.[Ee][Nn][Aa][Bb][Ll][Ee][Dd])
      case "$_ggk=$_ggv" in
        "hook.ggscan.command=$_ggp" | hook.ggscan.event=pre-push | hook.ggscan.enabled=true | hook.pre-push.enabled=true) ;;
        *) eval "export GIT_CONFIG_KEY_$_ggi=zshenv.scrubbed" ;;
      esac ;;
    esac
    _ggi=$((_ggi + 1))
  done
  _ggj=0
  for _ggw in "hook.ggscan.command $_ggp" "hook.ggscan.event pre-push" "hook.ggscan.enabled true" "hook.pre-push.enabled true"; do
    _ggwk=${_ggw%% *} _ggwv=${_ggw#* }
    _ggj=$((_ggj + 1))
    _ggn=${GIT_CONFIG_COUNT:-0}
    case $_ggn in '' | *[!0-9]* | ?????* | 0?*) _ggn=0 ;; esac
    _ggi=0 _ggf=
    while [ "$_ggi" -lt "$_ggn" ]; do
      eval "_ggk=\${GIT_CONFIG_KEY_$_ggi-} _ggv=\${GIT_CONFIG_VALUE_$_ggi-} _ggs=\${GIT_CONFIG_KEY_$_ggi+set}"
      if [ "$_ggv" = "$_ggwv" ]; then
        if [ -z "$_ggs" ] && { [ "$_ggwk" = hook.ggscan.command ] || [ "$_ggi" = "$_ggj" ]; }; then eval "export GIT_CONFIG_KEY_$_ggi=$_ggwk"; _ggk=$_ggwk; fi
        [ "$_ggk" = "$_ggwk" ] && _ggf=1
      fi
      case $_ggk in [Ii][Nn][Cc][Ll][Uu][Dd][Ee].* | [Ii][Nn][Cc][Ll][Uu][Dd][Ee][Ii][Ff].*) _ggf= ;; esac
      _ggi=$((_ggi + 1))
    done
    if [ -z "$_ggf" ]; then
      eval "export GIT_CONFIG_KEY_$_ggn=\$_ggwk GIT_CONFIG_VALUE_$_ggn=\$_ggwv"
      export GIT_CONFIG_COUNT=$((_ggn + 1))
    fi
  done
fi
# Any scrubbed KEY_i left (VALUE_i set, KEY_i not) would make git refuse every command ("missing config key"): name it an inert
# key so git ignores its value. Never a forced entry: those were repaired or appended above (5 Dec 2026 incident: the launcher
# scrubbed KEY_2..4, whose values "pre-push"/"true" were not repaired, and git failed in every office session).
_ggn=${GIT_CONFIG_COUNT:-0}
case $_ggn in '' | *[!0-9]* | ?????* | 0?*) _ggn=0 ;; esac
_ggi=0
while [ "$_ggi" -lt "$_ggn" ]; do
  eval "_ggs=\${GIT_CONFIG_KEY_$_ggi+set}"
  [ -n "$_ggs" ] || eval "export GIT_CONFIG_KEY_$_ggi=zshenv.scrubbed"
  _ggi=$((_ggi + 1))
done
unset _ggp _ggw _ggwk _ggwv _ggn _ggi _ggj _ggf _ggk _ggv _ggs
# END forced-scan-command
ZEOF
fi

GC="git config --file $GITCONF"
$GC core.hooksPath "$PREFIX" || exit 1
# 5 Dec 2026: the command is forced in the environment, never set in a file (--unset-all: exit 5 is "was not there", fine).
# Round 27: the event goes the same way, so the file never holds one without the other (see the header).
for _k in hook.ggscan.command hook.ggscan.event; do
    $GC --unset-all $_k; rc=$?; [ "$rc" -eq 0 ] || [ "$rc" -eq 5 ] || { echo "apply-user.sh: could not remove $_k from $GITCONF (git config exit $rc)" >&2; exit 1; }
done

if [ -n "$RENDER" ]; then
    # the 3 Dec form sets _ggr and _ggu on the two lines before _ggh=: start there, or the guard alone would read them unset (T14, 10 Dec 2026)
    START='^_ggh='; grep -q '^_ggr=' "$ZSHENV" && START='^_ggr='
    awk -v start="$START" '$0 ~ start && !p {p=1} p {print} /^unset _ggh / {p=0}' "$ZSHENV" > "$RENDER/zshenv-guard.r7"
    echo "rendered into $RENDER (nothing live was changed)"
    exit 0
fi

# round 10, changed 5 Dec 2026 and 10 Dec 2026 (round 27): neither hook.ggscan.event nor hook.ggscan.command stays in each fixed-path git's system config
# (both are forced in the environment). A failure here warns; it does not stop the install.
# gforced GIT ARGS...: GIT with no HOME and exactly the five forced entries (each one quoted word; round 2 replaced the word-split $FORCED string)
gforced() { _g=$1; shift
    env -i PATH=/usr/bin:/bin HOME=/nonexistent GIT_CONFIG_COUNT=5 \
        GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="$PREFIX" \
        GIT_CONFIG_KEY_1=hook.ggscan.command GIT_CONFIG_VALUE_1="$PREFIX/ggshield-prepush-scan" \
        GIT_CONFIG_KEY_2=hook.ggscan.event GIT_CONFIG_VALUE_2=pre-push \
        GIT_CONFIG_KEY_3=hook.ggscan.enabled GIT_CONFIG_VALUE_3=true \
        GIT_CONFIG_KEY_4=hook.pre-push.enabled GIT_CONFIG_VALUE_4=true \
        $GENV "$_g" "$@"
}
# round 30: a switch-off key in a config file the user or a repo owner can write: hook.ggscan.enabled that is false, or any hook.pre-push.* key (git's hook.<event>.enabled, which
# Homebrew git 2.56 knows and Apple Git 2.54 ignores). The forced environment outvotes the key, but a process with no forced environment (and a repo's own .git/config, which
# nothing can pin then: named limit) would run no scan. Only warns, like the other post-checks.
switchoff() { # GIT LABEL SCOPE-ARGS...: warn about those keys in the file GIT reads with SCOPE-ARGS (--system, or --file F), includes not followed
    _g=$1; _l=$2; shift 2
    _o=$(env -u GIT_CONFIG_SYSTEM -u GIT_CONFIG_NOSYSTEM -u GIT_CONFIG_GLOBAL $GENV "$_g" config "$@" --name-only --get-regexp '^hook[.]pre-push[.]' 2>/dev/null) &&
        echo "apply-user.sh: WARNING: $_l sets a hook.pre-push.* key ($(printf '%s' "$_o" | tr '\n' ' ')): it can switch every pre-push hook off; remove it" >&2
    _o=$(env -u GIT_CONFIG_SYSTEM -u GIT_CONFIG_NOSYSTEM -u GIT_CONFIG_GLOBAL $GENV "$_g" config "$@" --type=bool --get-all hook.ggscan.enabled 2>/dev/null) &&
        printf '%s\n' "$_o" | grep -Fxq false &&
        echo "apply-user.sh: WARNING: $_l sets hook.ggscan.enabled to false: it can switch the scan off; remove it" >&2
    # round 31: an empty hook.ggscan.event resets git's event list (measured 11 Dec 2026 on Homebrew git 2.56.1 and Apple Git 2.54.0): `git hook list pre-push` then finds nothing; any value but pre-push is flagged
    # -z and NUL turned to "|": $(...) would drop a trailing empty value (`event =` last in the file), which is the case to catch
    env -u GIT_CONFIG_SYSTEM -u GIT_CONFIG_NOSYSTEM -u GIT_CONFIG_GLOBAL $GENV "$_g" config "$@" --get-all hook.ggscan.event >/dev/null 2>&1 &&
        _o=$(env -u GIT_CONFIG_SYSTEM -u GIT_CONFIG_NOSYSTEM -u GIT_CONFIG_GLOBAL $GENV "$_g" config "$@" --get-all -z hook.ggscan.event 2>/dev/null | tr '\000' '|' | sed 's/pre-push|//g') &&
        [ -n "$_o" ] &&
        echo "apply-user.sh: WARNING: $_l sets hook.ggscan.event to an empty or another value: an empty one switches the config hook off for a git with no forced environment; remove it" >&2
    return 0
}
for g in $SYSGITS; do
    [ -x "$g" ] || continue
    sf=$(dirname "$(dirname "$g")")/etc/gitconfig
    if [ -f "$sf" ] && [ ! -e "$sf.bak-ggscan-forced-20261205" ]; then cp -p "$sf" "$sf.bak-ggscan-forced-20261205" || echo "apply-user.sh: WARNING: cannot back up $sf" >&2; fi
    sgok=1
    for hk in hook.ggscan.event hook.ggscan.command; do
        env -u GIT_CONFIG_SYSTEM -u GIT_CONFIG_NOSYSTEM -u GIT_CONFIG_GLOBAL $GENV "$g" config --system --unset-all "$hk"; rc=$?
        if [ "$rc" -ne 0 ] && [ "$rc" -ne 5 ]; then sgok=0; echo "apply-user.sh: WARNING: could not remove $hk from the system config of $g (git config exit $rc)" >&2; fi
    done
    [ "$sgok" -eq 0 ] || echo "apply-user.sh: hook.ggscan.event and hook.ggscan.command removed from the system config of $g"
    # round 29: the include of the root-owned /etc/gitconfig, added once (--get-all with --system does not follow includes; a fixed-string match on the whole value)
    if env -u GIT_CONFIG_SYSTEM -u GIT_CONFIG_NOSYSTEM -u GIT_CONFIG_GLOBAL $GENV "$g" config --system --fixed-value --get include.path "$ETCGC" >/dev/null 2>&1; then
        echo "apply-user.sh: the system config of $g already includes $ETCGC"
    elif env -u GIT_CONFIG_SYSTEM -u GIT_CONFIG_NOSYSTEM -u GIT_CONFIG_GLOBAL $GENV "$g" config --system --add include.path "$ETCGC"; then
        echo "apply-user.sh: the system config of $g now includes $ETCGC (it holds the event and the command, root-owned)"
    else
        echo "apply-user.sh: WARNING: could not add the include of $ETCGC to the system config of $g: without the forced environment that git then runs no config hook" >&2
    fi
    # no HOME, no forced environment: a file origin other than the root-owned $ETCGC is a user-owned copy (only the origin column is printed, never the value);
    # round 29: $ETCGC itself must give each key exactly once (that is how this git scans with no env)
    for hk in hook.ggscan.command hook.ggscan.event; do
        all=$(env -i PATH=/usr/bin:/bin HOME=/nonexistent $GENV "$g" config --show-origin --get-all "$hk" 2>/dev/null | awk -F'\t' '{print $1}' | sort | uniq -c)
        left=$(printf '%s\n' "$all" | awk -v e="file:$ETCGC" '$2 != "" && $2 != e {printf "%s ", $2}')
        inetc=$(printf '%s\n' "$all" | awk -v e="file:$ETCGC" '$2 == e {print $1}')
        if [ -n "$left" ]; then echo "apply-user.sh: WARNING: $g still reads $hk from: $left(a user-owned copy; only $ETCGC may hold it)" >&2
        elif [ "${inetc:-0}" = 1 ]; then echo "apply-user.sh: $g: with no environment, $hk comes from $ETCGC only (root-owned), once"
        else echo "apply-user.sh: WARNING: $g reads $hk ${inetc:-0} times from $ETCGC, not once: with no forced environment it runs no config hook (is install.sh's block in $ETCGC?)" >&2; fi
    done
    switchoff "$g" "the system config of $g" --system
    # with the forced entries: each of the four hook keys has one value from "command line:" (the command: only that one value at all)
    for hk in hook.ggscan.command hook.ggscan.event hook.ggscan.enabled hook.pre-push.enabled; do
        got=$(gforced "$g" config --show-origin --get-all "$hk" 2>/dev/null | awk -F'\t' '$1 == "command line:" {n++} END {print n + 0}')
        case $got in
        1) echo "apply-user.sh: $g: with the forced environment $hk comes from the command line once" ;;
        *) echo "apply-user.sh: WARNING: $g: with the forced environment $hk comes from the command line $got times, not once" >&2 ;;
        esac
    done
done

command -v git >/dev/null 2>&1 && switchoff git "$GITCONF" --file "$GITCONF"
# round 31: the XDG global file too (git reads it as well); only in a live run, where HOME_DIR is the real home
[ -z "$RENDER" ] && [ -f "$HOME_DIR/.config/git/config" ] && command -v git >/dev/null 2>&1 && switchoff git "$HOME_DIR/.config/git/config" --file "$HOME_DIR/.config/git/config"
if [ "$LAUNCHCTL" -eq 1 ]; then
    # same command the agent runs at load (it keeps its own guard for a foreign GIT_CONFIG_COUNT), so a GUI app started from now on sees the new folder
    cmd=$(plutil -extract ProgramArguments.2 raw -o - "$PLIST") && /bin/sh -c "$cmd" || echo "apply-user.sh: could not re-set the launchd variables (they apply at next login)" >&2
fi
echo "apply-user.sh: done. Backups: $ZSHENV.bak-r7 $PLIST.bak-r7 $GITCONF.bak-r7 (and *.bak-ggscan-forced-20261205 beside them)"
echo "Shells and apps started BEFORE this keep their old GIT_CONFIG_* environment (no forced scan command) until they restart; the old user-owned folder is left in place for them."
