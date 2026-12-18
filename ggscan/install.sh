#!/bin/sh
# install.sh -- puts the machine-wide git hook files on a root-owned path and points the user's config at them.
# Round 8, 21 Nov 2026 (round 7: 20 Nov 2026, d_01M7X64ATMXTZ9Y2J3C4Z2ABBZ root-owned folder, changed only through this script;
# d_01M7X64FDKQ1Z28H81ZH9FNB4C the scan is a git config hook). EMBARGOED: no detail on public surfaces.
#
#   Jeremy's one command is printed by make-command.sh (from /bin/zsh -f, absolute paths). It does NOT run this file from the
#   user-writable source folder: an inline root shell copies install.sh into a root-only temp dir, checks the sha-256 of THAT copy
#   against the pin on the command line, and runs the copy (round 8, security's findings 2 and 3). Never run `sudo sh install.sh`.
#   sh install.sh --prefix DIR [--etc-gitconfig FILE] [--no-apply]   no root: TEST MODE (no chown, no parent check, no user-config apply)
#   sh install.sh --check-only [--prefix DIR]                        no root, changes nothing: checks every parent of PREFIX is root-owned
#
# What it does, in order (any failure stops it before the user's config is touched):
#   0. (root) refuses unless it runs from a root-owned work dir made by the command line. Copies files/ and apply-user.sh from the
#      source folder (--from) into that work dir while the dir is still closed to everyone else, owns the copy as root, and checks
#      the COPY against the manifest embedded below: every entry must match, none missing or extra. Only then is the dir opened for
#      reading. The sha-256 pin on this script therefore covers the whole tree, and nothing the user can write is read after the check.
#   1. refuses unless every existing parent of PREFIX is a real directory, owned by root, not group- or other-writable, no ACL;
#   2. builds PREFIX.new.<pid> from the checked copy (root:wheel; 0755 when the file has an exec bit, else 0644; symlinks recreated),
#      writes ggshield-pinned-manifest beside them (round 3, 5 Dec 2026: the f and l lines of the manifest below, root:wheel 0644: the pin the
#      root-owned drift script ggshield-hooks-drift.sh checks itself and the folder against), checks the staged copy against the manifest;
#   3. runs files/ggshield-hookchain-test.sh against the staged folder AS THE INVOKING USER (never as root);
#   4. swaps it into PREFIX (the previous PREFIX, if any, is kept as PREFIX.old.<pid> until step 5 passes);
#   5. re-runs the same tests against the installed PREFIX, then removes PREFIX.old.<pid>; on failure swaps the old one back;
#   6. prints the sha-256 of every installed file;
#   6b. puts the same hook.ggscan config hook into the root-owned /etc/gitconfig (a marked block; the rest of the file is kept);
#   7. runs the checked copy of apply-user.sh as the invoking user (zshenv, launchd agent, ~/.gitconfig, each with a .bak-r7). Since 5 Dec
#      hook.ggscan.command is forced through GIT_CONFIG_* (zshenv and the launchd agent) and removed from ~/.gitconfig; since round 27 (10 Dec 2026) the event is removed from it too (an event without the command aborts a push to a file:// or path remote).
#      Round 29: each Homebrew/local git's own system config gets `[include] path = /etc/gitconfig` (the root-owned block of step 6b holds BOTH keys), so that git scans with no forced environment too.
#      Round 10, changed in round 27: the same step removes both keys from the system config of /opt/homebrew/bin/git and /usr/local/bin/git (as the user).
# Named limits (not closed by this script; the push scan is a hook, and a hook can be turned off by whoever runs git):
#   - git push --no-verify;
#   - `-c` or a later `GIT_CONFIG_*` entry, always (they beat the forced folder; round 12: measured with the folder present):
#     for example `git -c core.hooksPath=<empty dir> -c hook.ggscan.enabled=false push` gives 0 scans, same class as --no-verify;
#   - the repo's own config or its includes, when the forced folder is absent (for example `git config hook.ggscan.enabled false` in
#     the repo);
#   - loss of the config files that name the hook: for APPLE git (/usr/bin/git) the root-owned /etc/gitconfig block holds it, so
#     GIT_CONFIG_NOSYSTEM=1 or GIT_CONFIG_SYSTEM=<other file> hides it (as do the overrides above); for HOMEBREW git (/opt/homebrew/bin/git, and /usr/local/bin/git)
#     it is written into that git's own system config, which the USER owns because /opt/homebrew is user-owned (round 10, step 7):
#     that guards against an ACCIDENTAL loss of HOME or of the global config, NOT a deliberate one (the user, or anything running as
#     the user, can edit or delete that file). No root anchor exists for Homebrew git.
# The old user-owned folder is NOT touched: shells started before this keep it in their environment. Undo: uninstall.sh (same kind
# of command line).
#
# The whole body is inside main(), and the file ends in `main "$@"; exit $?`, so the shell has parsed everything before it runs a line.
main() {
set -u
umask 022
# Nothing from the caller's environment decides what runs: fixed PATH, no ENV / BASH_ENV / CDPATH. The home of the user is read
# with dscl from SUDO_USER, never from $HOME (sudo on macOS keeps the user's HOME and has no secure_path).
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH
unset ENV BASH_ENV CDPATH
HERE=$(cd "$(dirname "$0")" && pwd -P) || exit 2

# ---- the manifest: kept inside a function so it is read with the script, not from the file again. Written by make-manifest.sh.
#   f SHA256 x|- NAME   regular file (x = executable)      l TARGET NAME   symlink      a SHA256 apply-user.sh
manifest() { cat <<'MANIFEST_EOF'
# MANIFEST-BEGIN
l ggshield-hookchain applypatch-msg
l ggshield-hookchain commit-msg
f e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855 - empty.yaml
l ggshield-hookchain fsmonitor-watchman
f a26f973d86b12b1e799437979c94b64142ef177e6b3370cfbcd0b2a37021f549 x ggshield-hookchain
f 53dae3d24e997621678505bff866ce9917aef2e6427b351b9ba3408248c2ec0f x ggshield-hookchain-test.sh
f e57838bd7241252bbd1224278f691c009bc543ecae6bd9c7bc1f66e720869b83 - ggshield-hookchain.sh
f dae9f4c6e2cc12b41d76b7b5dd64c9ce663d51cecee40d76451f4c3069a9c8af x ggshield-hooks-drift.sh
f 5a73703d199fba71100f02a575f5739a7d3cdc88a26def997f230130b223bc99 - ggshield-judge.py
f b03f50054877c1a163ef6a0755fd34a3269fab4c7095d304e290066110025cfe - ggshield-oversize.py
f 23f0b69955d210f75b18c52f586736c723ae96e035e3c2d49fcc73052f87d60a - ggshield-precheck.py
f 7ead021b1f7b7e6b6baebca1ea2bb0fc86e8feff90f3a383717c7e5072b536e6 x ggshield-prepush-scan
l ggshield-prepush-scan ggshield-staged-scan
l ggshield-hookchain p4-changelist
l ggshield-hookchain p4-post-changelist
l ggshield-hookchain p4-pre-submit
l ggshield-hookchain p4-prepare-changelist
l ggshield-hookchain post-applypatch
l ggshield-hookchain post-checkout
l ggshield-hookchain post-commit
l ggshield-hookchain post-index-change
l ggshield-hookchain post-merge
l ggshield-hookchain post-receive
l ggshield-hookchain post-rewrite
l ggshield-hookchain post-update
l ggshield-hookchain pre-applypatch
l ggshield-hookchain pre-auto-gc
f 1e6830b205d7add26552e64a056afd27634cf8475805927a6459be868badb020 x pre-commit
l ggshield-hookchain pre-merge-commit
f 9c00de07b5c3d3789cdb01a0561757cb07c37061521d14f6a7fb5f35b429062d x pre-push
l ggshield-hookchain pre-rebase
l ggshield-hookchain pre-receive
l ggshield-hookchain prepare-commit-msg
l ggshield-hookchain proc-receive
l ggshield-hookchain push-to-checkout
l ggshield-hookchain reference-transaction
l ggshield-hookchain sendemail-validate
l ggshield-hookchain update
a d73a05b1474072c630cbe3d28af11cd7a103f661d98b3091de73b62b7af6e5f3 apply-user.sh
# MANIFEST-END
MANIFEST_EOF
}
PINNAME=ggshield-pinned-manifest   # round 3: written by this script from the manifest above, never copied from the source tree
pin_content() { manifest | awk '$1=="f" || $1=="l"'; }
# one line per difference between the folder DIR and the manifest's files/ entries; nothing printed = identical.
# With the second argument `pin` (the staged and the installed folder) the folder must also hold PINNAME, exactly pin_content, a plain file.
manifest_problems() { # DIR [pin]
    d=$1; withpin=${2:-}
    if [ "$withpin" = pin ]; then
        if [ -L "$d/$PINNAME" ] || [ ! -f "$d/$PINNAME" ]; then echo "missing or not a regular file: $PINNAME"
        else
            [ "$(shasum -a 256 < "$d/$PINNAME" | cut -d' ' -f1)" = "$(pin_content | shasum -a 256 | cut -d' ' -f1)" ] || echo "content differs: $PINNAME"
            [ ! -x "$d/$PINNAME" ] || echo "executable bit differs: $PINNAME"
        fi
    fi
    manifest | while read -r kind a b c; do
        case $kind in
        f) p=$d/$c
           if [ -L "$p" ] || [ ! -f "$p" ]; then echo "missing or not a regular file: $c"; continue; fi
           [ "$(shasum -a 256 < "$p" | cut -d' ' -f1)" = "$a" ] || echo "content differs: $c"
           x=-; [ -x "$p" ] && x=x
           [ "$x" = "$b" ] || echo "executable bit differs: $c" ;;
        l) p=$d/$b
           if [ ! -L "$p" ]; then echo "missing or not a symlink: $b"; continue; fi
           [ "$(readlink "$p")" = "$a" ] || echo "link target differs: $b" ;;
        esac
    done
    ls -A "$d" | while IFS= read -r n; do
        [ "$withpin" = pin ] && [ "$n" = "$PINNAME" ] && continue
        manifest | N=$n awk '($1=="f"&&$4==ENVIRON["N"])||($1=="l"&&$3==ENVIRON["N"]){f=1} END{exit !f}' || echo "extra entry: $n"
    done
    # round 9: a name with a newline splits into pieces in the loop above (the pieces can be manifest names); count entries with
    # find -print0 (one NUL per entry) and compare with the manifest's f and l lines
    _have=$(find "$d" -mindepth 1 -maxdepth 1 -print0 | tr -cd '\0' | wc -c | tr -d ' ')
    _want=$(manifest | awk '$1=="f"||$1=="l"' | wc -l | tr -d ' ')
    [ "$withpin" = pin ] && _want=$((_want + 1))
    [ "$_have" = "$_want" ] || echo "extra entry: the folder holds $_have entries, the manifest lists $_want (a name with a newline, or an extra or missing entry)"
}
apply_ok() { # the work dir's copy of apply-user.sh
    [ -f "$WORK/apply-user.sh" ] && [ ! -L "$WORK/apply-user.sh" ] &&
        [ "$(shasum -a 256 < "$WORK/apply-user.sh" | cut -d' ' -f1)" = "$(manifest | awk '$1=="a"{print $2}')" ]
}
apply_gate() { apply_ok || { echo "install.sh: apply-user.sh does not match the manifest; refusing to run it" >&2; exit 1; }; }

PREFIX=/usr/local/libexec/ggshield-git-hooks
APPLY=1; CHECK_ONLY=0; FROM=; WORK=; ETCGC=; ETCGC_SET=0
while [ $# -gt 0 ]; do
    case $1 in
    --prefix) PREFIX=$2; shift 2 ;;
    --no-apply) APPLY=0; shift ;;
    --check-only) CHECK_ONLY=1; shift ;;
    --from) FROM=$2; shift 2 ;;
    --work) WORK=$2; shift 2 ;;
    --etc-gitconfig) ETCGC=$2; ETCGC_SET=1; shift 2 ;;
    *) echo "install.sh: unknown argument $1" >&2; exit 2 ;;
    esac
done
case $PREFIX in /*) ;; *) echo "install.sh: --prefix must be absolute" >&2; exit 2 ;; esac
case $PREFIX in *[!A-Za-z0-9._/-]*) echo "install.sh: --prefix may hold only letters, digits and . _ / -" >&2; exit 2 ;; esac
case $PREFIX in */) echo "install.sh: --prefix must not end in /" >&2; exit 2 ;; esac
[ "$(basename "$PREFIX")" = ggshield-git-hooks ] || [ "$(id -u)" -ne 0 ] || { echo "install.sh: as root the prefix must end in /ggshield-git-hooks" >&2; exit 2; }
for _a in "$FROM" "$WORK" "$ETCGC"; do
    case $_a in '' | /*) ;; *) echo "install.sh: --from, --work and --etc-gitconfig must be absolute" >&2; exit 2 ;; esac
    case $_a in *[!A-Za-z0-9._/-]*) echo "install.sh: --from, --work and --etc-gitconfig may hold only letters, digits and . _ / -" >&2; exit 2 ;; esac
done

ROOTMODE=0; [ "$(id -u)" -eq 0 ] && ROOTMODE=1
if [ "$ROOTMODE" -eq 0 ] && [ "$CHECK_ONLY" -eq 0 ] && [ "$PREFIX" = /usr/local/libexec/ggshield-git-hooks ]; then
    echo "install.sh: the real path needs root, through the command line on the page (make-command.sh prints it), or give --prefix DIR for a test install without root" >&2; exit 2
fi
[ "$ROOTMODE" -eq 1 ] && [ "$ETCGC_SET" -eq 0 ] && ETCGC=/etc/gitconfig

# ---- 1. every existing parent root-owned all the way up
check_parents() { # DIR_TO_START
    d=$1; bad=0
    while [ "$d" != / ]; do
        if [ -e "$d" ]; then
            set -- $(stat -f '%u %Sp' "$d")
            u=$1; m=$2
            real=$(cd "$d" && pwd -P)
            # round 17: `ls -lde` prints the directory's OWN ACL entries on the lines after its mode line. The flag in column 11 is "@" (not "+")
            # when the directory also has an extended attribute, so it cannot be the only ACL check.
            aclflag=$(ls -lde "$d" | sed -n 1p | cut -c11)
            acln=$(ls -lde "$d" | sed 1d | grep -c '^ *[0-9][0-9]*: ')
            ok=1
            [ -L "$d" ] && ok=0; [ "$real" = "$d" ] || ok=0; [ "$u" = 0 ] || ok=0
            [ "$(printf %s "$m" | cut -c6)" = - ] || ok=0
            [ "$(printf %s "$m" | cut -c9)" = - ] || ok=0
            [ "$aclflag" = + ] && ok=0
            [ "$acln" = 0 ] || ok=0
            if [ "$ok" -eq 1 ]; then echo "  ok   $d  (uid $u, $m)"; else echo "  BAD  $d  (uid $u, $m, real $real, acl [flag $aclflag, $acln entries])"; bad=1; fi
        else
            echo "  --   $d  (does not exist yet; root creates it root:wheel 0755)"
        fi
        d=$(dirname "$d")
    done
    set -- $(stat -f '%u %Sp' /)
    if [ "$1" = 0 ] && [ "$(printf %s "$2" | cut -c6)" = - ] && [ "$(printf %s "$2" | cut -c9)" = - ]; then echo "  ok   /  (uid $1, $2)"; else echo "  BAD  /  (uid $1, $2)"; bad=1; fi
    return $bad
}
if [ "$ROOTMODE" -eq 1 ] || [ "$CHECK_ONLY" -eq 1 ]; then
    echo "Parents of $PREFIX:"
    if ! check_parents "$(dirname "$PREFIX")"; then echo "install.sh: a parent is not root-owned and closed to the user, so nothing is installed" >&2; exit 1; fi
fi
[ "$CHECK_ONLY" -eq 1 ] && exit 0

# ---- who runs the tests and the apply step
RUNAS=
if [ "$ROOTMODE" -eq 1 ]; then
    [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ] || { echo "install.sh: run it through the command line on the page (SUDO_USER is needed to run the tests and the user-config step as the user, never as root)" >&2; exit 2; }
    case $SUDO_USER in *[!A-Za-z0-9._-]*) echo "install.sh: SUDO_USER holds an unexpected character" >&2; exit 2 ;; esac
    _uid=$(id -u "$SUDO_USER" 2>/dev/null) || { echo "install.sh: no such user $SUDO_USER" >&2; exit 2; }
    [ "$_uid" != 0 ] && [ "$_uid" = "${SUDO_UID:-x}" ] || { echo "install.sh: SUDO_USER and SUDO_UID disagree" >&2; exit 2; }
    RUNAS="/usr/bin/sudo -u $SUDO_USER -H"
    USER_HOME=$(dscl . -read "/Users/$SUDO_USER" NFSHomeDirectory 2>/dev/null | sed -n 's/^NFSHomeDirectory: //p')
    [ -d "$USER_HOME" ] || { echo "install.sh: cannot find the home of $SUDO_USER" >&2; exit 2; }
    HOME=/var/root; export HOME   # root's own: nothing root runs reads the user's home
    # this copy must be the root-owned one the command line made: in a root-owned dir nobody else can write, next to --work
    [ -n "$FROM" ] && [ "$WORK" = "$HERE" ] && [ "$0" -ef "$HERE/install.sh" ] && [ "$(stat -f %u "$HERE")" = 0 ] && [ "$(stat -f %u "$HERE/install.sh")" = 0 ] &&
        [ "$(stat -f %Sp "$HERE" | cut -c6)" = - ] && [ "$(stat -f %Sp "$HERE" | cut -c9)" = - ] &&
        [ "$(stat -f %Sp "$HERE/install.sh" | cut -c6)" = - ] && [ "$(stat -f %Sp "$HERE/install.sh" | cut -c9)" = - ] ||
        { echo "install.sh: as root it runs only from the root-owned copy the command line makes (make-command.sh prints it); refusing" >&2; exit 2; }
    OWNWORK=0
else
    USER_HOME=${HOME:-}
    [ -n "$FROM" ] || FROM=$HERE
    OWNWORK=0
    if [ -z "$WORK" ]; then WORK=$(mktemp -d /tmp/ggshield-install-work.XXXXXX) || exit 2; OWNWORK=1; fi
fi
USERPATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin
GUARD=
cleanup() {
    [ -n "$GUARD" ] && { if [ "$ROOTMODE" -eq 1 ]; then $RUNAS /bin/rm -rf "$GUARD"; else rm -rf "$GUARD"; fi; }
    case $WORK in /private/tmp/ggshield-run.* | /tmp/ggshield-run.*) OWNWORK=1 ;; esac   # the command line's own temp dir (also in test mode)
    if [ "$ROOTMODE" -eq 1 ] || [ "$OWNWORK" -eq 1 ]; then rm -rf "$WORK"; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

# ---- 0. take the source tree into the work dir, then check THE COPY against the manifest, before anything is staged or run.
# The work dir is root-only until the check has passed (the command line made it 0700), so the copy cannot change under the check.
# cp -P never follows a symlink; a swapped or planted entry shows up as a difference in the manifest check, which refuses.
[ -d "$FROM" ] || { echo "install.sh: the source folder $FROM is missing" >&2; exit 2; }
[ -e "$WORK/files" ] || [ -e "$WORK/apply-user.sh" ] && { echo "install.sh: $WORK already holds a copy of the tree" >&2; exit 2; }
# Round 17: a size cap on the copy. ulimit -f 2048 (512-byte blocks: 1 MiB per file written; the largest real file is about 31 KB) is set
# in a subshell, so a file in the source tree that is larger, or grows while it is copied, kills the cp instead of filling the disk.
if ! ( ulimit -f 2048 && cp -RP "$FROM/files" "$WORK/files" && cp -P "$FROM/apply-user.sh" "$WORK/apply-user.sh" ); then
    echo "install.sh: cannot copy the tree from $FROM (a file over 1 MiB, or a failed copy)" >&2; exit 1
fi
[ "$ROOTMODE" -eq 1 ] && { chown -R root:wheel "$WORK" || exit 1; }
probs=
[ -d "$WORK/files" ] && [ ! -L "$WORK/files" ] || probs="files is not a plain folder"
if [ -z "$probs" ]; then
    probs=$(manifest_problems "$WORK/files")
fi
apply_ok || probs="${probs:+$probs
}apply-user.sh does not match the manifest"
if [ -n "$probs" ]; then
    echo "install.sh: the source tree in $FROM does not match the manifest embedded in this script. Nothing was staged or installed:" >&2
    printf '%s\n' "$probs" | sed 's/^/  /' >&2
    exit 1
fi
for need in pre-push pre-commit ggshield-prepush-scan ggshield-staged-scan ggshield-hookchain ggshield-hookchain.sh ggshield-judge.py ggshield-oversize.py ggshield-precheck.py empty.yaml ggshield-hookchain-test.sh; do
    [ -f "$WORK/files/$need" ] || { echo "install.sh: $WORK/files/$need missing" >&2; exit 2; }
done
# Round 4 (6 Dec 2026, security B2): the scan takes ggshield and python3 from /usr/local/bin, and those may be symlinks. As root, refuse unless the REALPATH of
# ggshield, of the interpreter its first line names (none for a compiled binary; `#!/usr/bin/env` is refused) and of python3 are regular files owned by root.
# (Not tested: group-writability of the target; the drift check names the same limit.) Test mode (no root) does not look: the folders are the real Mac's.
if [ "$ROOTMODE" -eq 1 ]; then
    tool_real() { # LABEL PATH : the realpath, refusing a missing or non-root one
        _r=$(/usr/bin/readlink -f "$2" 2>/dev/null)
        case $_r in /*) ;; *) echo "install.sh: the scan's $1 ($2) is missing or cannot be resolved; the scan would refuse every push" >&2; exit 1 ;; esac
        [ -f "$_r" ] && [ -x "$_r" ] || { echo "install.sh: the scan's $1 ($2) does not resolve to an executable regular file ($_r)" >&2; exit 1; }
        [ "$(stat -f %u "$_r")" = 0 ] || { echo "install.sh: the scan's $1 ($2) resolves to $_r, which is not owned by root ($(stat -f %Su:%Sg "$_r"))" >&2; exit 1; }
        printf '%s\n' "$_r"
    }
    _ggr=$(tool_real ggshield /usr/local/bin/ggshield) || exit 1
    if [ "$(LC_ALL=C head -c 2 "$_ggr")" = '#!' ]; then
        _ggi=$(LC_ALL=C head -n 1 "$_ggr" | sed 's/^#![[:space:]]*//' | awk '{print $1}')
        case $_ggi in
        /usr/bin/env | */env) echo "install.sh: ggshield ($_ggr) starts through $_ggi, which finds its interpreter on PATH; refusing" >&2; exit 1 ;;
        /*) tool_real "ggshield's interpreter" "$_ggi" >/dev/null || exit 1 ;;
        *) echo "install.sh: ggshield ($_ggr) names an interpreter that is not an absolute path; refusing" >&2; exit 1 ;;
        esac
    fi
    tool_real python3 /usr/local/bin/python3 >/dev/null || exit 1
    # round 6: the scan's fixed PATH puts /usr/local/bin before /usr/bin, so a git, ssh or awk there is what the scan runs: when present, it must be root-owned too
    for _t in git ssh awk; do
        if [ -e "/usr/local/bin/$_t" ] || [ -L "/usr/local/bin/$_t" ]; then tool_real "$_t" "/usr/local/bin/$_t" >/dev/null || exit 1; fi
    done
fi
# checked: no one else can write it (root-owned, or in test mode the user's own), so now the user may read it (apply-user.sh runs as the user)
chmod -R go-w "$WORK" && chmod -R go+rX "$WORK" && chmod 755 "$WORK" || exit 1

if [ "$ROOTMODE" -eq 1 ]; then
    GUARD=$($RUNAS /usr/bin/mktemp -d /private/tmp/ggshield-install.XXXXXX) || exit 2
    apply_gate
    $RUNAS /usr/bin/env -u ENV -u BASH_ENV -u CDPATH PATH="$USERPATH" /bin/sh "$WORK/apply-user.sh" --prefix "$PREFIX" --render "$GUARD" >/dev/null || { echo "install.sh: cannot render the new user config" >&2; exit 1; }
else
    GUARD=$(mktemp -d /tmp/ggshield-install.XXXXXX) || exit 2
    if [ -f "$USER_HOME/.zshenv" ] && [ -f "$USER_HOME/Library/LaunchAgents/dev.runcove.git-hookspath.plist" ]; then
        apply_gate
        /bin/sh "$WORK/apply-user.sh" --prefix "$PREFIX" --render "$GUARD" >/dev/null || { echo "install.sh: cannot render the new user config" >&2; exit 1; }
    fi
fi

# ---- 2. stage, from the checked copy
PARENT=$(dirname "$PREFIX")
mkdir -p "$PARENT" || exit 1
STAGE=$PREFIX.new.$$
OLDKEEP=$PREFIX.old.$$
[ -e "$STAGE" ] && { echo "install.sh: $STAGE exists" >&2; exit 1; }
mkdir "$STAGE" || exit 1
chmod 755 "$STAGE"
[ "$ROOTMODE" -eq 1 ] && chown root:wheel "$STAGE"
fail() { echo "install.sh: $*" >&2; rm -rf "$STAGE"; exit 1; }
for f in "$WORK"/files/*; do
    n=$(basename "$f")
    if [ -L "$f" ]; then
        ln -s "$(readlink "$f")" "$STAGE/$n" || fail "cannot link $n"
        [ "$ROOTMODE" -eq 1 ] && { chown -h root:wheel "$STAGE/$n" || fail "chown $n"; }
    else
        mode=644; [ -x "$f" ] && mode=755
        if [ "$ROOTMODE" -eq 1 ]; then install -m $mode -o root -g wheel "$f" "$STAGE/$n" || fail "cannot install $n"
        else install -m $mode "$f" "$STAGE/$n" || fail "cannot install $n"; fi
    fi
done
# round 3: the pin file the drift script reads, made here from the manifest this (pinned) script embeds, never taken from the user's tree
pin_content > "$STAGE/$PINNAME" || fail "cannot write $PINNAME"
chmod 644 "$STAGE/$PINNAME" || fail "chmod $PINNAME"
[ "$ROOTMODE" -eq 1 ] && { chown root:wheel "$STAGE/$PINNAME" || fail "chown $PINNAME"; }
probs=$(manifest_problems "$STAGE" pin)
[ -z "$probs" ] || { printf '%s\n' "$probs" | sed 's/^/  /' >&2; fail "the staged copy does not match the manifest"; }
for l in "$STAGE"/*; do [ -L "$l" ] && [ ! -e "$l" ] && fail "dangling link $(basename "$l")"; done

# ---- 3 and 5. tests as the user, against a folder. Root never reads or writes a file the user can replace: the test output goes
# to a file root opens inside the root-owned work dir, the guard copy is written by the user's own shell.
run_tests() { # DIR LABEL
    echo "== tests against $2 ($1)"
    out=$WORK/test-output.$$
    G=
    if [ -f "$GUARD/zshenv-guard.r7" ]; then
        # the guard checks its own _ggh value: point the copy at the folder under test
        d=$(cd "$1" && pwd -P)
        if [ "$ROOTMODE" -eq 1 ]; then $RUNAS /bin/sh -c 'sed "s|^_ggh=.*|_ggh=\"$3\"|" "$1" > "$2"' _ "$GUARD/zshenv-guard.r7" "$GUARD/guard-under-test" "$d" || return 1
        else sed "s|^_ggh=.*|_ggh=\"$d\"|" "$GUARD/zshenv-guard.r7" > "$GUARD/guard-under-test" || return 1; fi
        G=$GUARD/guard-under-test
    fi
    if [ "$ROOTMODE" -eq 1 ]; then $RUNAS /usr/bin/env -u ENV -u BASH_ENV -u CDPATH PATH="$USERPATH" ZSHENV_GUARD="$G" "$1/ggshield-hookchain-test.sh" "$1" >"$out" 2>&1 </dev/null; rc=$?
    else env PATH="$USERPATH" ZSHENV_GUARD="$G" "$1/ggshield-hookchain-test.sh" "$1" >"$out" 2>&1 </dev/null; rc=$?; fi
    pass=$(grep -c '^PASS' "$out"); failn=$(grep -c '^FAIL' "$out")
    grep '^FAIL\|^INFO\|ALL PASS\|FAILED' "$out"
    echo "== $2: $pass PASS, $failn FAIL (exit $rc)"
    if [ "$rc" -ne 0 ]; then echo "-- last lines of the test output:"; tail -40 "$out"; fi
    rm -f "$out"
    [ "$rc" -eq 0 ] && [ "$failn" -eq 0 ] && [ "$pass" -gt 0 ]
}
run_tests "$STAGE" "the staged folder" || fail "the tests failed on the staged folder; nothing was installed"

# ---- 4. swap
if [ -e "$PREFIX" ] || [ -L "$PREFIX" ]; then mv "$PREFIX" "$OLDKEEP" || fail "cannot move the old $PREFIX aside"; fi
# An interrupt between these two mv leaves no PREFIX at all (the old one is at $OLDKEEP, the new one at $STAGE). On a RE-install (the
# config already names PREFIX) a push then fails closed ("cannot exec") wherever hook.ggscan.command is visible: ~/.gitconfig for every
# git, /etc/gitconfig for Apple git, the git's own system config for Homebrew or /usr/local git. It does NOT fail closed where only the
# forced core.hooksPath names the folder (HOME or the global config gone, and the git's system config without the hook or hidden
# by GIT_CONFIG_NOSYSTEM=1): git finds no hook there and the push goes out UNSCANNED until install.sh is run again. On a first install
# nothing names PREFIX yet, so the push is as before the install. Re-running install.sh repairs it.
mv "$STAGE" "$PREFIX" || { [ -e "$OLDKEEP" ] && mv "$OLDKEEP" "$PREFIX"; fail "cannot move the staged folder into place"; }

# ---- 5. tests on the installed folder
if ! run_tests "$PREFIX" "the installed folder"; then
    echo "install.sh: the tests failed on the installed folder; putting the previous one back" >&2
    rm -rf "$PREFIX"; [ -e "$OLDKEEP" ] && mv "$OLDKEEP" "$PREFIX"
    exit 1
fi
[ -e "$OLDKEEP" ] && rm -rf "$OLDKEEP"

# ---- 6. what is installed
echo "== installed in $PREFIX (owner and mode, sha-256):"
for f in "$PREFIX"/*; do
    if [ -L "$f" ]; then continue; fi
    printf '%s %s %s  %s\n' "$(stat -f '%Su:%Sg' "$f")" "$(stat -f '%Sp' "$f")" "$(shasum -a 256 < "$f" | cut -d' ' -f1)" "$(basename "$f")"
done
echo "   + $(find "$PREFIX" -type l | wc -l | tr -d ' ') symlinks to ggshield-hookchain ($(stat -f '%Su:%Sg' "$PREFIX/commit-msg"))"
echo "   folder: $(stat -f '%Su:%Sg %Sp' "$PREFIX")"

# ---- 6b. the same config hook in the root-owned system git config (round 8, security's finding 5). Git reads it for everyone, also
# under `env -i`, HOME=/nonexistent and GIT_CONFIG_GLOBAL=/dev/null, so the scan no longer hangs on ~/.gitconfig alone. A marked
# block is added; the rest of the file is kept. Git dedups the same hook name from two files (measured: one scan per push).
BEGIN_MARK='# BEGIN ggshield-prepush (install.sh round 8, 21 Nov 2026; removed by uninstall.sh)'
END_MARK='# END ggshield-prepush'
etc_force() { # FILE: mode 0644, root:wheel when running as root, then check both
    chmod 0644 "$1" || return 1
    [ "$ROOTMODE" -ne 1 ] || chown root:wheel "$1" || return 1
    [ "$(stat -f %Sp "$1")" = -rw-r--r-- ] || return 1
    [ "$ROOTMODE" -ne 1 ] || [ "$(stat -f %u:%g "$1")" = 0:0 ] || return 1
}
etc_apply() {
    f=$ETCGC
    [ -n "$f" ] || { echo "== test mode: no system git config written (give --etc-gitconfig FILE to test that step)"; return 0; }
    if [ "$ROOTMODE" -eq 1 ]; then
        check_parents "$(cd "$(dirname "$f")" && pwd -P)" >/dev/null || { echo "install.sh: the folder of $f or a parent is not root-owned and closed to the user; not writing it" >&2; return 1; }
    fi
    if [ -e "$f" ] || [ -L "$f" ]; then
        [ -f "$f" ] && [ ! -L "$f" ] || { echo "install.sh: $f is not a plain file; leaving it alone" >&2; return 1; }
        [ "$ROOTMODE" -eq 0 ] || [ "$(stat -f %u "$f")" = 0 ] || { echo "install.sh: $f is not root-owned; leaving it alone" >&2; return 1; }
    fi
    tmp=$f.new.$$
    if [ -f "$f" ]; then awk -v b="$BEGIN_MARK" -v e="$END_MARK" '$0==b{s=1;next} $0==e{s=0;next} !s' "$f" > "$tmp" || return 1
    else : > "$tmp" || return 1; fi
    { printf '%s\n[hook "ggscan"]\n\tevent = pre-push\n\tcommand = %s/ggshield-prepush-scan\n%s\n' "$BEGIN_MARK" "$PREFIX" "$END_MARK"; } >> "$tmp" || return 1
    chmod 644 "$tmp"; [ "$ROOTMODE" -eq 1 ] && chown root:wheel "$tmp"
    [ -f "$f" ] && [ ! -e "$f.pre-r8" ] && { cp -p "$f" "$f.pre-r8" || return 1; }
    mv -f "$tmp" "$f" || { rm -f "$tmp"; return 1; }
    # Round 17: after the write, /etc/gitconfig is forced to 0644 (and root:wheel as root) and checked, whatever mode the earlier file had.
    if ! etc_force "$f"; then
        echo "install.sh: cannot set $f to mode 0644 owned by root; restoring it" >&2
        if [ -f "$f.pre-r8" ]; then cp -p "$f.pre-r8" "$f"; else rm -f "$f"; fi
        return 1
    fi
    # Round 17: read back what a git with a CLEAN environment (env -i: no GIT_CONFIG_*, no HOME, so no global config) reads for the hook,
    # with the file each value came from, and accept exactly one value: this file's. (--get would return the last of several values,
    # and --file would not show a second value from an include or another file.) In test mode the scratch file stands in for /etc/gitconfig.
    want=$(printf 'file:%s\t%s' "$f" "$PREFIX/ggshield-prepush-scan")
    _sys=; if [ "$ROOTMODE" -ne 1 ] || [ "$f" != /etc/gitconfig ]; then _sys=$f; fi
    got=$(cd / && $RUNAS /usr/bin/env -i GIT_CONFIG_GLOBAL=/dev/null ${_sys:+GIT_CONFIG_SYSTEM=$_sys} /usr/bin/git config --show-origin --get-all hook.ggscan.command 2>/dev/null)
    if [ "$got" != "$want" ]; then
        echo "install.sh: a git with a clean environment does not read exactly one hook.ggscan.command from $f (got: $got); restoring it" >&2
        if [ -f "$f.pre-r8" ]; then cp -p "$f.pre-r8" "$f"; else rm -f "$f"; fi
        etc_force "$f" 2>/dev/null
        return 1
    fi
    echo "== $f: hook.ggscan (pre-push, $PREFIX/ggshield-prepush-scan) added, $(stat -f '%Su:%Sg %Sp' "$f")"
}
etc_apply || { echo "install.sh: the folder is installed but the system git config step failed (nothing else changed)" >&2; exit 1; }

# ---- 7. user config
if [ "$APPLY" -eq 1 ] && [ "$ROOTMODE" -eq 1 ]; then
    echo "== applying the user config as $SUDO_USER"
    apply_gate
    if ! $RUNAS /usr/bin/env -u ENV -u BASH_ENV -u CDPATH PATH="$USERPATH" /bin/sh "$WORK/apply-user.sh" --prefix "$PREFIX" --system-gits "/opt/homebrew/bin/git /usr/local/bin/git"; then
        echo "install.sh: the folder is installed but the user config step failed. Run it yourself, no sudo: sh $FROM/apply-user.sh" >&2
        exit 1
    fi
elif [ "$ROOTMODE" -eq 1 ]; then
    echo "== --no-apply: the user config is unchanged. Apply it with, no sudo: sh $FROM/apply-user.sh"
else
    echo "== test mode: the user config was not applied"
fi
echo "install.sh: done."
}
main "$@"; exit $?
