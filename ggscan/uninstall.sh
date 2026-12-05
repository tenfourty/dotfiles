#!/bin/sh
# uninstall.sh -- undo of install.sh (round 7, 20 Nov 2026; hardened in round 8, 21 Nov 2026). Returns to the round-6 state: the
# user-owned folder ~/Library/Application Support/ggshield/git-hooks, with the scan inside its pre-push, and no git config hook
# (also removes the block install.sh added to the root-owned /etc/gitconfig).
# Run it through the command line make-command.sh prints (an inline root shell copies this file into a root-only temp dir, checks the
# copy's sha-256 against the pin, runs the copy; never `sudo sh uninstall.sh`). Test mode, no root:
#   sh uninstall.sh --prefix DIR --home DIR [--etc-gitconfig FILE] [--system-gits "GIT ..."] [--git-env NAME=VAL] [--etc-uid UID]
# Order (the user's config never points at a folder that is gone):
#   1. undo-user.sh as the invoking user: zshenv, launchd agent and ~/.gitconfig back on the user-owned folder, hook.ggscan removed;
#   2. the user-owned folder is checked; if you deleted it, it is rebuilt from the installed folder plus r6/ (the round-6 pre-push and
#      test), as the invoking user;
#   3. the block is taken out of /etc/gitconfig, then the root-owned PREFIX is removed (and /usr/local/libexec when that leaves it empty).
# The whole body is inside main(); the file ends in `main "$@"; exit $?` so the shell has parsed it all before it runs a line.
main() {
set -u
umask 022
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH
unset ENV BASH_ENV CDPATH
HERE=$(cd "$(dirname "$0")" && pwd -P) || exit 2
SRC=$HERE
PREFIX=/usr/local/libexec/ggshield-git-hooks
HOME_DIR=
FROM=; WORK=; ETCGC=; ETCGC_SET=0
T_SYSGITS=; T_GENV=; T_ETCUID=; T_LCTL=   # test mode only (round 11): --system-gits "GIT ..." and one --git-env NAME=VAL, passed on to undo-user.sh; --etc-uid UID (round 12) is the owner --etc-gitconfig is expected to have (root mode: always 0), refused as root
while [ $# -gt 0 ]; do
    case $1 in
    --prefix) PREFIX=$2; shift 2 ;;
    --home) HOME_DIR=$2; shift 2 ;;
    --from) FROM=$2; shift 2 ;;
    --work) WORK=$2; shift 2 ;;
    --etc-gitconfig) ETCGC=$2; ETCGC_SET=1; shift 2 ;;
    --system-gits) T_SYSGITS=$2; shift 2 ;;
    --git-env) T_GENV=$2; shift 2 ;;
    --etc-uid) T_ETCUID=$2; shift 2 ;;
    --launchctl) T_LCTL=$2; shift 2 ;;   # test mode only (round 2): a stand-in for /bin/launchctl, called as `CMD bootout gui/UID/LABEL`
    *) echo "uninstall.sh: unknown argument $1" >&2; exit 2 ;;
    esac
done
case $PREFIX in /*) ;; *) echo "uninstall.sh: --prefix must be absolute" >&2; exit 2 ;; esac
case $PREFIX in *[!A-Za-z0-9._/-]*) echo "uninstall.sh: --prefix may hold only letters, digits and . _ / -" >&2; exit 2 ;; esac
for _a in "$FROM" "$WORK" "$ETCGC" "$HOME_DIR"; do
    case $_a in '' | /*) ;; *) echo "uninstall.sh: --from, --work, --etc-gitconfig and --home must be absolute" >&2; exit 2 ;; esac
done
[ "$(basename "$PREFIX")" = ggshield-git-hooks ] || [ "$(id -u)" -ne 0 ] || { echo "uninstall.sh: as root the prefix must end in /ggshield-git-hooks" >&2; exit 2; }
ROOTMODE=0; [ "$(id -u)" -eq 0 ] && ROOTMODE=1
[ "$ROOTMODE" -eq 0 ] || [ -z "$T_SYSGITS$T_GENV$T_ETCUID$T_LCTL" ] || { echo "uninstall.sh: --system-gits, --git-env, --etc-uid and --launchctl are test options; as root the list is fixed" >&2; exit 2; }
# Round 17: the work dir the command line made (/private/tmp/ggshield-run.XXXXXX, holding only the copy of this script) is removed on
# every exit, and so are the temp files below if the script stops before it has removed them itself. As root $WORK is removed only after
# the check below has shown it is this script's own root-owned folder (WORKCHK=1); in test mode only a /tmp/ggshield-run.* or
# /private/tmp/ggshield-run.* folder is removed.
_ot=; tmp=; WORKCHK=0
cleanup() {
    [ -z "$tmp" ] || rm -f "$tmp"
    [ -z "$_ot" ] || { rm -f "$_ot/p"; rmdir "$_ot" 2>/dev/null; }
    [ "$WORKCHK" -eq 1 ] || return 0
    case $WORK in '' | *..*) return 0 ;; esac
    if [ "$ROOTMODE" -eq 1 ]; then rm -rf "$WORK"
    else case $WORK in /private/tmp/ggshield-run.* | /tmp/ggshield-run.*) rm -rf "$WORK" ;; esac; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
RUNAS=
if [ "$ROOTMODE" -eq 1 ]; then
    [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ] || { echo "uninstall.sh: run it through the command line on the page (SUDO_USER is needed)" >&2; exit 2; }
    case $SUDO_USER in *[!A-Za-z0-9._-]*) echo "uninstall.sh: SUDO_USER holds an unexpected character" >&2; exit 2 ;; esac
    _uid=$(id -u "$SUDO_USER" 2>/dev/null) || { echo "uninstall.sh: no such user $SUDO_USER" >&2; exit 2; }
    [ "$_uid" != 0 ] && [ "$_uid" = "${SUDO_UID:-x}" ] || { echo "uninstall.sh: SUDO_USER and SUDO_UID disagree" >&2; exit 2; }
    [ -n "$FROM" ] && [ "$WORK" = "$HERE" ] && [ "$0" -ef "$HERE/uninstall.sh" ] && [ "$(stat -f %u "$HERE")" = 0 ] && [ "$(stat -f %u "$HERE/uninstall.sh")" = 0 ] &&
        [ "$(stat -f %Sp "$HERE" | cut -c6)" = - ] && [ "$(stat -f %Sp "$HERE" | cut -c9)" = - ] ||
        { echo "uninstall.sh: as root it runs only from the root-owned copy the command line makes; refusing" >&2; exit 2; }
    WORKCHK=1
    SRC=$FROM   # undo-user.sh and r6/ are read and run as the user, never as root
    RUNAS="/usr/bin/sudo -u $SUDO_USER -H"
    HOME=/var/root; export HOME
    [ -n "$HOME_DIR" ] || HOME_DIR=$(dscl . -read "/Users/$SUDO_USER" NFSHomeDirectory 2>/dev/null | sed -n 's/^NFSHomeDirectory: //p')
    [ "$ETCGC_SET" -eq 1 ] || ETCGC=/etc/gitconfig
else
    [ -z "$FROM" ] || SRC=$FROM
    WORKCHK=1
    [ -n "$HOME_DIR" ] || { echo "uninstall.sh: test mode needs --home DIR" >&2; exit 2; }
    [ "$PREFIX" != /usr/local/libexec/ggshield-git-hooks ] || { echo "uninstall.sh: the real path needs root" >&2; exit 2; }
fi
[ -d "$HOME_DIR" ] || { echo "uninstall.sh: no home directory $HOME_DIR" >&2; exit 2; }
[ -d "$PREFIX" ] || { echo "uninstall.sh: $PREFIX does not exist (nothing installed?)" >&2; exit 2; }
OLD="$HOME_DIR/Library/Application Support/ggshield/git-hooks"
USERPATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin
as_user() { if [ "$ROOTMODE" -eq 1 ]; then $RUNAS /usr/bin/env -u ENV -u BASH_ENV -u CDPATH PATH="$USERPATH" "$@"; else env PATH="$USERPATH" "$@"; fi; }

# ---- 2 first (build what the config will point at), 1 after, 3 last
# round 9: the user-owned pre-push is read through a checked copy, never opened in place by a root shell (a FIFO or a symlink there
# would hang or feed root other bytes): refuse a non-regular file, copy it once with cat as the user, check the copy, grep the copy.
old_has_scan() {
    [ -f "$OLD/pre-push" ] && [ ! -L "$OLD/pre-push" ] || return 1
    _ot=$(mktemp -d /private/tmp/ggshield-un.XXXXXX) || return 1
    as_user /bin/cat "$OLD/pre-push" > "$_ot/p" 2>/dev/null
    [ -f "$_ot/p" ] && [ ! -L "$_ot/p" ] && grep -q ggshield-judge.py "$_ot/p"; _or=$?
    rm -f "$_ot/p"; rmdir "$_ot"; _ot=; return $_or
}
if [ -e "$OLD/pre-push" ] || [ -L "$OLD/pre-push" ]; then
    [ -f "$OLD/pre-push" ] && [ ! -L "$OLD/pre-push" ] || { echo "uninstall.sh: $OLD/pre-push is not a plain file (a FIFO, a link, a folder?); stopping before anything is removed" >&2; exit 1; }
fi
if ! old_has_scan; then
    echo "== rebuilding $OLD from $PREFIX and r6/"
    as_user mkdir -p "$OLD" || exit 1
    for f in "$PREFIX"/*; do
        n=$(basename "$f")
        case $n in pre-push | ggshield-prepush-scan | ggshield-hookchain-test.sh) continue ;; esac
        if [ -L "$f" ]; then as_user ln -sf "$(readlink "$f")" "$OLD/$n" || exit 1
        elif [ -x "$f" ]; then as_user /bin/sh -c 'cp -f "$1" "$2" && chmod 700 "$2"' _ "$f" "$OLD/$n" || exit 1
        else as_user /bin/sh -c 'cp -f "$1" "$2" && chmod 600 "$2"' _ "$f" "$OLD/$n" || exit 1; fi
    done
    as_user /bin/sh -c 'cp -f "$1" "$3/pre-push" && cp -f "$2" "$3/ggshield-hookchain-test.sh" && chmod 700 "$3/pre-push" "$3/ggshield-hookchain-test.sh"' _ "$SRC/r6/pre-push" "$SRC/r6/ggshield-hookchain-test.sh" "$OLD" || exit 1
fi
[ -x "$OLD/pre-push" ] && old_has_scan || { echo "uninstall.sh: $OLD/pre-push is not the scanning hook; stopping before anything is removed" >&2; exit 1; }

# Round 12: a /etc/gitconfig (--etc-gitconfig) that is NOT owned by root (root mode; in test mode only with --etc-uid UID, the expected owner) and still holds
# the block names PREFIX, so uninstall stops here, before anything is changed or PREFIX is removed.
EXPUID=; [ "$ROOTMODE" -eq 1 ] && EXPUID=0; [ "$ROOTMODE" -eq 1 ] || EXPUID=$T_ETCUID
etc_foreign() { [ -n "$EXPUID" ] && [ -n "$ETCGC" ] && [ -f "$ETCGC" ] && [ ! -L "$ETCGC" ] && [ "$(stat -f %u "$ETCGC")" != "$EXPUID" ]; }
if etc_foreign && grep -qF '# BEGIN ggshield-prepush' "$ETCGC"; then
    echo "uninstall.sh: $ETCGC is not owned by uid $EXPUID but still holds the ggshield block, which names $PREFIX; stopping before anything is removed. Take the block out by hand (or have root do it), then run uninstall.sh again." >&2; exit 1
fi

echo "== undo of the user config"
if [ "$ROOTMODE" -eq 1 ]; then as_user /bin/sh "$SRC/undo-user.sh" --prefix "$PREFIX" --system-gits "/opt/homebrew/bin/git /usr/local/bin/git" || { echo "uninstall.sh: undo-user.sh failed; stopping before $PREFIX is removed. The user-level pointers (zshenv, launchd agent, ~/.gitconfig) ALREADY point at the old folder $OLD again. Fix the system git config named above (remove the hook.ggscan section by hand), then run uninstall.sh again." >&2; exit 1; }
else as_user /bin/sh "$SRC/undo-user.sh" --prefix "$PREFIX" --home "$HOME_DIR" --no-launchctl --system-gits "$T_SYSGITS" ${T_GENV:+--git-env "$T_GENV"} || { echo "uninstall.sh: undo-user.sh failed; stopping before $PREFIX is removed. The user-level pointers (zshenv, launchd agent, ~/.gitconfig) ALREADY point at the old folder $OLD again. Fix the system git config named above (remove the hook.ggscan section by hand), then run uninstall.sh again." >&2; exit 1; }; fi

# the block install.sh added to the system git config: taken out, the rest of the file kept; a file install.sh created (no .pre-r8 copy) goes
if [ -n "$ETCGC" ] && [ -f "$ETCGC" ] && [ ! -L "$ETCGC" ]; then
    BEGIN_MARK='# BEGIN ggshield-prepush (install.sh round 8, 21 Nov 2026; removed by uninstall.sh)'
    END_MARK='# END ggshield-prepush'
    if ! etc_foreign; then
        tmp=$ETCGC.new.$$
        awk -v b="$BEGIN_MARK" -v e="$END_MARK" '$0==b{s=1;next} $0==e{s=0;next} !s' "$ETCGC" > "$tmp" || exit 1
        if [ ! -e "$ETCGC.pre-r8" ] && ! grep -q '[^[:space:]]' "$tmp"; then
            rm -f "$tmp" "$ETCGC"; tmp=; echo "== $ETCGC removed (install.sh had created it)"
        else
            chmod 644 "$tmp"; [ "$ROOTMODE" -eq 1 ] && chown root:wheel "$tmp"
            mv -f "$tmp" "$ETCGC" || exit 1; tmp=
            # Round 17: after the write the file is forced to mode 0644 (root:wheel as root) and checked
            chmod 0644 "$ETCGC" && { [ "$ROOTMODE" -ne 1 ] || chown root:wheel "$ETCGC"; } && [ "$(stat -f %Sp "$ETCGC")" = -rw-r--r-- ] &&
                { [ "$ROOTMODE" -ne 1 ] || [ "$(stat -f %u:%g "$ETCGC")" = 0:0 ]; } ||
                { echo "uninstall.sh: cannot set $ETCGC to mode 0644 owned by root (the block is out); stopping before $PREFIX is removed" >&2; exit 1; }
            echo "== the ggshield block is out of $ETCGC (the rest is kept)"
        fi
        rm -f "$ETCGC.pre-r8"
    else
        echo "uninstall.sh: $ETCGC is not root-owned; left alone" >&2
    fi
fi

# Round 2 (5 Dec 2026, security nit): the hourly drift agent (the user LaunchAgent dev.runcove.ggshield-hooks-drift, loaded by hand from drift/)
# runs a script inside PREFIX. Left loaded it would report the missing folder as drift every hour and forever, so it is booted out here
# (as root: launchctl bootout gui/<uid>/<label>; "not loaded" is fine) and its plist is renamed to <plist>.removed-by-uninstall, so a login does not
# load it again (rename it back and `launchctl bootstrap gui/<uid> <plist>` to undo). A failed bootout is a warning, not a refusal: the folder
# is still taken out. Test mode: only with --launchctl CMD (the stand-in is called as `CMD bootout gui/<uid>/<label>`), else nothing is booted out.
DLABEL=dev.runcove.ggshield-hooks-drift; DPL="$HOME_DIR/Library/LaunchAgents/$DLABEL.plist"
if [ "$ROOTMODE" -eq 1 ]; then _duid=$_uid; _dl=/bin/launchctl; else _duid=$(id -u); _dl=$T_LCTL; fi
if [ -n "$_dl" ]; then
    _dout=$("$_dl" bootout "gui/$_duid/$DLABEL" 2>&1 </dev/null); _drc=$?
    case $_drc in
    0) echo "== the drift agent $DLABEL is unloaded" ;;
    3 | 113 | 36) echo "== the drift agent $DLABEL was not loaded" ;;   # launchctl: 3 = no such process, 113 = could not find service, 36 = not running
    *) echo "uninstall.sh: WARNING: could not unload $DLABEL (launchctl rc $_drc: $(printf '%s' "$_dout" | head -n 1)); unload it by hand: launchctl bootout gui/$_duid/$DLABEL" >&2 ;;
    esac
else echo "== test mode without --launchctl: the drift agent is not touched"; fi
if [ -e "$DPL" ] || [ -L "$DPL" ]; then
    as_user /bin/mv -f "$DPL" "$DPL.removed-by-uninstall" && echo "== $DPL renamed to $DPL.removed-by-uninstall" ||
        echo "uninstall.sh: WARNING: could not rename $DPL; remove it by hand, or it loads again at login" >&2
fi

echo "== removing $PREFIX"
rm -rf "$PREFIX" || exit 1
rmdir "$(dirname "$PREFIX")" 2>/dev/null
echo "uninstall.sh: done. The scan is back inside $OLD/pre-push; new shells see it. A shell or app started while the root-owned folder was installed still has that path in its environment, which is gone now: a push from it is NOT scanned until it is restarted. Restart them (or log out)."
}
main "$@"; exit $?
