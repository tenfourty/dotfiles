#!/bin/sh
# ggshield-hooks-drift.sh -- hourly check that the Mac's machine-wide git hooks are still the ones install.sh put in place.
# EMBARGOED (runcove-0cn27.256, item 3): no detail on public surfaces. Detector only: it changes nothing but its own state files.
#
# Checks (every difference is one finding; any finding = drift):
#   1. ROOT (/usr/local/libexec/ggshield-git-hooks) holds exactly the manifest's entries: each regular file's sha-256 (the found sha is
#      in the finding, so a second, different change alerts again), its exec bit (0755 / 0644 exactly), each symlink's target; no missing,
#      no extra entry, no name with a slash. The manifest is install.sh's embedded one ("f SHA x|- NAME", "l TARGET NAME"; "a" ignored),
#      copied by install.sh (as root, from the manifest it embeds and has just checked) into pinned-manifest beside this script; drift/make-pin.sh makes the
#      same file in the source tree for the tests, and the two must stay byte-identical to install.sh's f and l lines.
#   2. ROOT, its files and every parent up to / are real, root-owned (files root:wheel), not group- or other-writable, with no ACL entry
#      (`ls -lde` prints any ACL line, also on a file that has extended attributes).
#   3. the forced git config really gives core.hooksPath = ROOT and hook.ggscan.command = ROOT/ggshield-prepush-scan (round 8, 5 Dec 2026,
#      d_01M92AS0AS5SMWCFEEJTW0ZC3K: the command is forced, not set in a file): launchd's GIT_CONFIG_COUNT must be exactly 5, every KEY_i/VALUE_i
#      below it is read (key names compared case-insensitively, as git does) and they are exactly these five keys, once each (round 2, 5 Dec 2026,
#      security's blocker: besides core.hooksPath and hook.ggscan.command also hook.ggscan.event=pre-push, hook.ggscan.enabled=true and
#      hook.pre-push.enabled=true, so no file, a repo's .git/config included, can switch the scan off), and git itself
#      (env -i, global and system config off) must answer ROOT, the scan path, pre-push, true and true;
#      launchd must set none of GIT_CONFIG_PARAMETERS, GIT_CONFIG_GLOBAL, GIT_CONFIG_SYSTEM, GIT_CONFIG_NOSYSTEM, XDG_CONFIG_HOME, and no HOME
#      other than the user's; and a zsh started with nothing but HOME and PATH, after reading /etc/zshenv and ~/.zshenv, must (a) answer ROOT,
#      (b) have exactly GIT_CONFIG_COUNT, GIT_CONFIG_KEY_0..4 and GIT_CONFIG_VALUE_0..4 as GIT_* variables, no GGSHIELD_* variable (the scan has no such override since round 3; one is a sign of someone steering it), no XDG_* variable and the same HOME, and
#      (c) show exactly five command-scope git keys, core.hooksPath, hook.ggscan.command, .event, .enabled and hook.pre-push.enabled (so a third forced key, GIT_CONFIG_PARAMETERS or GIT_CONFIG_GLOBAL turning
#      ggscan off is a finding; `git hook list` cannot be trusted for that: it still lists a hook disabled through -c or GIT_CONFIG_*).
#      The plist must name ROOT, set COUNT 5 and name KEY_1..KEY_4 with their values (command with ROOT/ggshield-prepush-scan, event pre-push, true, true). The forced values are handed to git through a 0600 file that sh sources, not on an argv (ps shows argv).
#   4. EACH of /usr/bin/git, /opt/homebrew/bin/git, /usr/local/bin/git that exists (on this Mac the first two: Apple Git 2.54.0 and Homebrew
#      git 2.56.0; both print `disabled<TAB>ggscan` from `git hook list` for a disabled hook, which is not the line `ggscan` this check
#      requires), with a clean environment (env -i HOME=...) and `include.path` / `includeIf` followed: the effective core.hooksPath is ROOT,
#      `git hook list pre-push` has the line `ggscan` (so not "disabled\tggscan"), hook.ggscan.enabled is not false, and hook.ggscan.command
#      is exactly ROOT/ggshield-prepush-scan, read with launchd's forced entries in the environment (round 8: git is run with env -i HOME=...
#      plus the forced COUNT/KEY/VALUE, since no file the user owns may hold the command any more): `git config --show-origin --get-all` must show it
#      exactly ONCE with origin `command line:`; and, in a scratch repository whose own .git/config holds hostile values (hook.ggscan.enabled=false,
#      an empty hook.ggscan.event=, hook.pre-push.enabled=false, a different command), the forced entries must still win (git config --get answers the forced
#      value for each of the four keys and `git hook list pre-push` lists plain `ggscan`: a finding if not); EACH value is compared (any other value is a finding); a copy in a file that is not root-owned
#      (~/.gitconfig, Homebrew's etc/gitconfig, an included file) is a finding of its own, and so is a non-file origin. A root-owned copy
#      (the /etc/gitconfig that install.sh round 8 wrote for /usr/bin/git) is tolerated: the user cannot change it and git runs one command. Also, for each of them: every config file it reads and every file those include (any condition,
#      git's depth of 10, loops and unexpandable paths are findings) is read for hook.ggscan.* / core.hooksPath and for git aliases that
#      start with `!`, carry -c / --config-env / --no-verify / -n, or mention hooksPath or hook.* (masked, value never shown).
#   5. the login shell (dscl UserShell) must be /bin/zsh: the probes in 3 are zsh only.
#   6. (round 3) the scrubbed-launcher row, a third zsh probe: quarterdeck's launcher drops every environment name containing KEY, so an
#      office session's shell starts with GIT_CONFIG_COUNT and GIT_CONFIG_VALUE_0..4 but no GIT_CONFIG_KEY_*. A zsh started that way (env -i
#      with exactly those, and nothing else) must end, after ~/.zshenv, with GIT_CONFIG_COUNT=5 and the five forced keys and values in
#      launchd's order, and git working. Every zsh probe now also reports a digest of its sorted GIT_CONFIG_COUNT/KEY_*/VALUE_* lines
#      (compared, never shown) and the exit code of `git config --list`.
#   0. (round 3, 5 Dec 2026, security's root pin) THIS SCRIPT IS ROOT-OWNED, in ROOT beside the hooks, and the pin is root-owned too:
#      ROOT/ggshield-pinned-manifest (written by install.sh from its own embedded manifest; it lists every other entry of ROOT, this script
#      included, and is the one name the folder check lets stand outside the pin). Before any check the script hashes ITSELF and compares the
#      sha-256 with its line in that pin; a pin that is missing, not a plain root-owned file, or writable by group/other, a missing line for
#      this script, or a different hash = ONE alert through qd ("refused to run"), nothing else checked, exit 3. (A script that was changed
#      cannot be trusted to report that itself: the real protection is that the user cannot write the root copy; this makes a stale or
#      replaced copy, such as a user-owned file run by an old plist, say so.)
# On drift: marker STATE/drift (time + findings), one alert through `qd post` per distinct set of findings (the Mac test timer's pattern:
# a failed qd leaves STATE/alert-failed and is retried next run, and the first clean run after it still posts), and one all-clear post when
# clean again. Exit 1 on drift. A check that cannot run (no pin, no /usr/bin/timeout) is itself drift. Every `die` (exit 2: cannot make the
# state folder or a temp file, unknown argument) writes to stderr (the launchd log) and posts one alert through qd when it can (deduplicated
# through STATE/died; cleared by the next run that finishes).
# WHAT IS PRINTED: a value only when its key is core.hooksPath (any case). Any other forced key is shown as section.…variable (or, when that
# does not look like a plain name, as key#<8 hex of its sha-256>), never whole, and its value never ("value not shown"). The hook.ggscan.command
# value is never shown (it can carry an environment assignment with a credential).
# Every printed value is one line of at most 200 characters (then an ellipsis); a GIT_CONFIG_COUNT that is not a plain number is not shown.
# Only a known git section is printed in a key (core, hook, url, http, ...); any other section turns the key into key#<hash>.
#
# TEST MODE is taken ONLY from the command-line flag `--test`, never from the environment, so `launchctl setenv GGDRIFT_TEST=1` (which a
# user agent inherits) cannot move a path or skip a check. The agent's plist runs `/usr/bin/env -i HOME=... /bin/sh <this>` with no
# argument; in a real run this script ignores every GGDRIFT_* variable, ignores $HOME (the home comes from dscl, under a timeout), and the
# only way to skip the root-owner checks is the flag. Test mode still checks modes, ACLs and every digest. `--print-config` prints the paths
# a run would use and exits (the tests use it to prove the environment is ignored).
#
# NAMED LIMITS (this check does NOT cover):
#   - an attacker running as the user: the agent plist (which names this script) and the user's config files are the user's; a plist edited
#     to run another script is not seen by this script (the script and its pin are root-owned since round 3, so they cannot be edited).
#     It detects accidents and tools such as `lefthook install`. Two more things the user owns are not read at all: the qd client
#     (the QD path the alert is posted with) and the STATE folder's dedup files, `refused` and `alerted-sig`. Whoever can write them
#     can swap the client for one that posts nothing, or plant the signature of a real finding so that it is never alerted again; the
#     check then runs, finds drift and reports nothing. A dead-man reader on STATE/last-clean (runcove-0cn27.256.3) would show the
#     silence, not prevent it.
#   - Round 4 (6 Dec 2026): section 5 below DOES look at the scan's tools, by realpath: /usr/local/bin/ggshield, the interpreter its first line names (none
#     for a compiled binary; `#!/usr/bin/env` is itself a finding) and /usr/local/bin/python3 must resolve to regular files owned by root. It does NOT test
#     group-writability of the target (a Python.framework python3.12 is root:admin 0775 on this Mac), so a member of admin can still replace one. DEVELOPER_DIR,
#     SDKROOT and TOOLCHAINS (which steer /usr/bin/python3, the Xcode shim; the scan no longer uses it and unsets them) are reported like GGSHIELD_* above.
#   - the scan's own tools (round 2, 5 Dec 2026; one fixed interpreter since 8 Dec): ggshield-prepush-scan takes ggshield and python3 from
#     /usr/local/bin only, not from PATH, so a file dropped into ~/.local/bin or a mise shim no longer stands in for the scanner. This check does
#     not look at those two files: /usr/local/bin is root-owned but not part of the manifest, so a root-run installer, brew or
#     any admin step that replaces /usr/local/bin/ggshield or python3 is not seen. Since 8 Dec the scan runs git and its other tools
#     from its own fixed PATH (/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin), never the caller's; only the three git paths above are probed.
#     Round 3 (6 Dec 2026): the scan has NO override of those folders (round 2's test-only GGSHIELD_TOOL_DIRS is gone from it; the suites run a
#     test copy). A GGSHIELD_* variable in the environment of a push therefore changes nothing, but one exported by a start-up file would
#     mean someone is trying to steer the scan, so the zsh probes still report any; launchd's environment and a one-off `GGSHIELD_X=y git push`
#     are not seen.
#   - the check runs from / with a clean environment: a repo's own .git/config and a worktree config are never
#     read (the global and system includeIf FILES are read, whatever their condition), so a repo-local `hook.ggscan.enabled=false`, `hook.pre-push.enabled=false` or `core.hooksPath` is not seen (round 30: the same keys in a global, system or included file ARE findings; with no forced environment nothing pins them against a repo's own config) (the forced environment outranks a repo's
#     hooksPath; nothing outranks `git -c`, `--no-verify`, or a process's own GIT_CONFIG_*).
#   - GIT_CONFIG_PARAMETERS (what `git -c` sets) overrides the COUNT/KEY/VALUE list: it is checked in launchd's environment only, never in a
#     running process; likewise a process started before the environment was set keeps its old one.
#   - zsh only: `zsh -c` and `zsh -l -i -c` (so /etc/zshenv, ~/.zshenv, .zprofile, .zshrc, .zlogin, $ZDOTDIR) are probed, not `zsh -i` without -l,
#     other shells, or a start-up file that behaves differently per terminal or per directory (the probe runs with TERM=dumb; this Mac's
#     ~/.zshrc, ~/.zprofile, ~/.zshenv and /etc/zshrc have no TERM-dumb early return, checked 2 Dec 2026: if one is added, the probe must stop using it).
#   - git aliases are read from the global, system and included files only; a REPO-LOCAL alias (.git/config) is never seen, and an
#     alias is judged by its words, so one that runs a script which then passes -c is not caught. bash, sh, fish and tools that start git
#     without a shell rely on launchd's environment alone. A start-up file that fakes the probe's own output (it runs in the user's shell
#     and can redefine echo or whence) is the attacker-as-the-user limit.
#   - only the three git paths above; a git elsewhere (mise, Xcode, a bundled git) is not read.
#   - a stopped, unloaded or never-run agent, and a `die` before the home or the qd client is known (no home: nothing to post with): a
#     dead-man reader on STATE/last-clean's age is runcove-0cn27.256.3.
PATH=/usr/bin:/bin:/usr/sbin:/sbin; export PATH
unset ENV BASH_ENV CDPATH
TO=/usr/bin/timeout
to() { s=$1; shift; if [ -x "$TO" ]; then "$TO" -k 5 "$s" "$@"; else "$@"; fi; } # -k 5: a zsh -i ignores SIGTERM, so it is killed 5 s after the TERM
now() { date -u +%Y-%m-%dT%H:%M:%SZ; }
QD=; STATE=
die() {
    echo "ggshield-hooks-drift: $*" >&2
    if [ -n "$QD" ] && [ -x "$QD" ]; then
        m="The Mac's git-hooks drift check could not run: $*"
        if [ -z "$STATE" ] || [ ! -d "$STATE" ] || [ "$(cat "$STATE/died" 2>/dev/null)" != "$m" ]; then
            if to 60 "$QD" --office jeremys-mac post --channel home --not-a-question "$m" </dev/null; then
                { [ -n "$STATE" ] && [ -d "$STATE" ] && printf '%s\n' "$m" > "$STATE/died"; } 2>/dev/null
            fi
        fi
    fi
    exit 2
}
HERE=$(cd "$(dirname "$0")" && pwd -P) || die "cannot find its own folder"
PINNAME=ggshield-pinned-manifest; SELFNAME=ggshield-hooks-drift.sh
TEST=0; PRINT=0; BAD=
for a in "$@"; do case $a in --test) TEST=1 ;; --print-config) PRINT=1 ;; *) BAD=$a ;; esac; done
if [ "$TEST" -eq 1 ]; then
    ROOT=${GGDRIFT_ROOT:?}; MANIFEST=${GGDRIFT_MANIFEST:-$HERE/pinned-manifest}; STATE=${GGDRIFT_STATE:?}
    QD=${GGDRIFT_QD:?}; PLIST=${GGDRIFT_PLIST:?}; GH=${GGDRIFT_HOME:?}; TO=${GGDRIFT_TIMEOUT:-/usr/bin/timeout}
    GITS=${GGDRIFT_GITS:-/usr/bin/git}; LSHELL=${GGDRIFT_SHELL:-/bin/zsh}; UO=${GGDRIFT_USEROWNED:-} # UO: test mode only, a file to treat as user-owned
    ETCGC=${GGDRIFT_ETCGC:-/etc/gitconfig} # test mode only: the file standing in for the root-owned /etc/gitconfig
else
    ROOT=/usr/local/libexec/ggshield-git-hooks; MANIFEST=$ROOT/$PINNAME
    GH=$(to 10 /usr/bin/dscl . -read "/Users/$(id -un)" NFSHomeDirectory </dev/null 2>/dev/null | awk '{print $2}')
    case $GH in /*) ;; *) die "cannot read the home directory of $(id -un)" ;; esac
    STATE=$GH/.local/state/ggshield-hooks-drift; QD=$GH/.local/bin/qd; PLIST=$GH/Library/LaunchAgents/dev.runcove.git-hookspath.plist
    GITS="/usr/bin/git /opt/homebrew/bin/git /usr/local/bin/git"; UO=; ETCGC=/etc/gitconfig
    LSHELL=$(to 10 /usr/bin/dscl . -read "/Users/$(id -un)" UserShell </dev/null 2>/dev/null | awk '{print $2}')
fi
if [ "$PRINT" -eq 1 ]; then echo "test=$TEST root=$ROOT state=$STATE qd=$QD home=$GH manifest=$MANIFEST"; exit 0; fi
[ -z "$BAD" ] || die "unknown argument $BAD"
mkdir -p "$STATE" || die "cannot make $STATE"
F=$(mktemp "$STATE/findings.XXXXXX") || die "cannot make a temp file in $STATE"
INCN=$(mktemp "$STATE/incn.XXXXXX") || die "cannot make a temp file in $STATE"
ZF=$(mktemp "$STATE/zprobe.XXXXXX") || die "cannot make a temp file in $STATE"
EF=; FEF=; RP=; RH=
trap 'rm -f "$F" "$EF" "$FEF" "$INCN" "$ZF"; [ -z "$RP" ] || rm -r -f "$RP"; [ -z "$RH" ] || rm -r -f "$RH"' EXIT
d() { printf '%s\n' "$*" >> "$F"; }
[ -x "$TO" ] || d "check ran without time limits: no $TO"
sha() { to 20 shasum -a 256 < "$1" 2>/dev/null | cut -d' ' -f1; }
# ---- 0: this script against the root-owned pin (round 3). Nothing else runs when it fails.
refuse() { # WHY: one alert (deduplicated through STATE/refused), exit 3
    echo "ggshield-hooks-drift: REFUSED to run: $*" >&2
    m="The Mac's git-hooks drift check REFUSED to run (its own script or its root-owned pin is not what install.sh put there): $*. No other check was made."
    if [ -x "$QD" ] && [ "$(cat "$STATE/refused" 2>/dev/null)" != "$m" ]; then
        if to 60 "$QD" --office jeremys-mac post --channel home --not-a-question "$m" </dev/null; then printf '%s\n' "$m" > "$STATE/refused" 2>/dev/null; fi
    fi
    exit 3
}
selfcheck() {
    [ -f "$MANIFEST" ] && [ ! -L "$MANIFEST" ] || refuse "no pin file at $MANIFEST"
    [ "$TEST" -eq 1 ] || [ "$(stat -f %u "$MANIFEST")" = 0 ] || refuse "the pin $MANIFEST is not root-owned ($(stat -f %Su:%Sg "$MANIFEST"))"
    case $(stat -f %Sp "$MANIFEST" | cut -c6,9) in *w*) refuse "the pin $MANIFEST is group- or other-writable" ;; esac
    [ -z "$(ls -lde "$MANIFEST" 2>/dev/null | sed 1d)" ] || refuse "the pin $MANIFEST has an ACL entry"
    _me=$(sha "$0"); _want=$(awk -v n="$SELFNAME" '$1=="f" && $4==n {print $2}' "$MANIFEST" 2>/dev/null)
    [ -n "$_me" ] || refuse "cannot hash itself ($(cap "$0"))"
    [ -n "$_want" ] || refuse "the pin has no line for $SELFNAME"
    [ "$(printf '%s\n' "$_want" | wc -l | tr -d ' ')" = 1 ] || refuse "the pin has more than one line for $SELFNAME"
    [ "$_me" = "$_want" ] || refuse "this script's sha-256 is $_me, the root-owned pin says $_want"
    rm -f "$STATE/refused"
}
closed() { # PATH: no group/other write, no ACL entry (ls -e), root-owned unless test mode
    m=$(stat -f %Sp "$1" 2>/dev/null) || { d "cannot stat $1"; return; }
    case $(printf %s "$m" | cut -c6,9) in *w*) d "$1 is group- or other-writable ($m)" ;; esac
    if ls -lde "$1" 2>/dev/null | sed 1d | grep -q .; then d "$1 has an ACL entry"; fi
    if [ "$TEST" -eq 0 ]; then [ "$(stat -f %u "$1")" = 0 ] || d "$1 is not root-owned ($(stat -f %Su:%Sg "$1"))"; fi
}
kshow() { # a config key, made safe to print: known-section.…variable, else key#<hash>; never the whole key (a key can hold a credential)
    case $1 in
    *.*) s=${1%%.*}; v=${1##*.}
         case $(printf %s "$s" | tr 'A-Z' 'a-z') in
         core|hook|url|http|https|credential|include|includeif|safe|user|init|remote|branch|filter|diff|protocol|alias|gpg|commit|pull|push|fetch|transfer|receive|uploadpack)
             case $v in [A-Za-z]*) case $v in *[!A-Za-z0-9-]*) ;; *) [ ${#v} -le 40 ] && { printf '%s.…%s' "$s" "$v"; return; } ;; esac ;; esac ;;
         esac ;;
    esac
    printf 'key#%s' "$(printf %s "$1" | shasum -a 256 | cut -c1-8)"
}
cap() { # a value that is allowed on screen (a core.hooksPath, a link target, a name): one line, at most 200 characters
    v=$(printf '%s' "$1" | tr '\n\r\t' '   ')
    if [ ${#v} -gt 200 ]; then printf '%s…' "$(printf '%s' "$v" | cut -c1-200)"; else printf '%s' "$v"; fi
}
shq() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; } # a value as one sh word, for a file that is sourced (never on an argv)
okname() { case $1 in [A-Z]*) case $1 in *[!A-Z0-9_]*) return 1 ;; esac; [ ${#1} -le 40 ] ;; *) return 1 ;; esac; }

selfcheck
# ---- 1 and 2: the folder against the pin
if [ ! -f "$MANIFEST" ] || [ -L "$MANIFEST" ]; then d "check cannot run: no pinned manifest at $MANIFEST"
elif [ ! -d "$ROOT" ] || [ -L "$ROOT" ]; then d "$ROOT is missing or not a real directory"
else
    closed "$ROOT"
    [ "$(stat -f %Lp "$ROOT")" = 755 ] || d "$ROOT mode is $(stat -f %Lp "$ROOT"), not 755"
    [ "$TEST" -eq 1 ] || [ "$(stat -f %Su:%Sg "$ROOT")" = root:wheel ] || d "$ROOT is $(stat -f %Su:%Sg "$ROOT"), not root:wheel"
    if [ "$TEST" -eq 0 ]; then
        p=$(dirname "$ROOT")
        while :; do
            if [ -L "$p" ]; then d "$p is a symlink"; elif [ ! -d "$p" ]; then d "$p is not a directory"; else closed "$p"; fi
            [ "$p" = / ] && break; p=$(dirname "$p")
        done
    fi
    names=$(mktemp "$STATE/names.XXXXXX") || die "cannot make a temp file in $STATE"
    # the pin file is the one entry no pin line can cover (it would have to hold its own hash): install.sh writes it root:wheel 0644 from the
    # manifest it embeds. In a real run it IS the pin in use, so it is held to that here; in test mode only when it sits in the folder.
    if [ -e "$ROOT/$PINNAME" ] || [ -L "$ROOT/$PINNAME" ]; then
        if [ -L "$ROOT/$PINNAME" ] || [ ! -f "$ROOT/$PINNAME" ]; then d "$PINNAME: not a regular file"
        else
            closed "$ROOT/$PINNAME"
            [ "$(stat -f %Lp "$ROOT/$PINNAME")" = 644 ] || d "$PINNAME: mode is $(stat -f %Lp "$ROOT/$PINNAME"), not 644"
            [ "$TEST" -eq 1 ] || [ "$(stat -f %Su:%Sg "$ROOT/$PINNAME")" = root:wheel ] || d "$PINNAME: owner is $(stat -f %Su:%Sg "$ROOT/$PINNAME"), not root:wheel"
        fi
    fi
    while read -r kind a b c; do
        case $kind in
        f) want=$a; x=$b; n=$c; p=$ROOT/$n ;;
        l) t=$a; n=$b; p=$ROOT/$n ;;
        *) continue ;;
        esac
        case $n in '' | . | .. | *[!A-Za-z0-9._-]*) d "the pin holds an unsafe name ($(kshow "$n"))"; continue ;; esac
        printf '%s\n' "$n" >> "$names"
        if [ "$kind" = f ]; then
            if [ -L "$p" ] || [ ! -f "$p" ]; then d "$n: missing or not a regular file"; continue; fi
            # round 33: a hash that comes back empty (an unreadable file, a shasum that failed or timed out) is "unreadable", not "sha-256 is , pinned ..."; either is a finding
            got=$(sha "$p")
            if [ -z "$got" ]; then d "$n: unreadable (pinned $want)"
            else [ "$got" = "$want" ] || d "$n: sha-256 is $got, pinned $want"; fi
            if [ "$x" = x ]; then mode=755; else mode=644; fi
            [ "$(stat -f %Lp "$p")" = "$mode" ] || d "$n: mode is $(stat -f %Lp "$p"), pinned $mode"
            closed "$p"
            [ "$TEST" -eq 1 ] || [ "$(stat -f %Su:%Sg "$p")" = root:wheel ] || d "$n: owner is $(stat -f %Su:%Sg "$p"), not root:wheel"
        else
            [ -L "$p" ] || { d "$n: missing or not a symlink"; continue; }
            [ "$(readlink "$p")" = "$t" ] || d "$n: points at $(cap "$(readlink "$p")"), pinned $t"
        fi
    done < "$MANIFEST"
    [ -s "$names" ] || d "check cannot run: pinned manifest lists nothing"
    LC_ALL=C ls -A "$ROOT" | LC_ALL=C sort > "$names.have"
    LC_ALL=C sort "$names" > "$names.want"
    LC_ALL=C comm -23 "$names.have" "$names.want" | grep -vxF "$PINNAME" | while read -r n; do d "$(cap "$n"): not in the pin (extra entry)"; done
    rm -f "$names" "$names.have" "$names.want"
fi

# ---- 3: the forced hooksPath, as git resolves it
lget() { # NAME: launchd's value
    if [ "$TEST" -eq 1 ]; then eval "printf '%s' \"\${GGDRIFT_L_$1-}\""; else to 10 /bin/launchctl getenv "$1" </dev/null 2>/dev/null; fi
}
for nm in GIT_CONFIG_PARAMETERS GIT_CONFIG_GLOBAL GIT_CONFIG_SYSTEM GIT_CONFIG_NOSYSTEM XDG_CONFIG_HOME DEVELOPER_DIR SDKROOT TOOLCHAINS \
    GIT_EXEC_PATH GIT_SSH GIT_SSH_COMMAND GIT_PROXY_COMMAND GIT_SSL_NO_VERIFY GIT_SSL_CAINFO GIT_SSL_CAPATH GIT_SSL_CERT GIT_SSL_KEY GIT_ASKPASS \
    GIT_SSH_VARIANT GIT_ALLOW_PROTOCOL GIT_CURL_VERBOSE GIT_CURL_FTP_NO_EPSV GIT_HTTP_LOW_SPEED_LIMIT GIT_HTTP_LOW_SPEED_TIME GIT_HTTP_USER_AGENT \
    GIT_HTTP_MAX_REQUESTS GIT_HTTP_PROACTIVE_AUTH GIT_SSL_VERSION SSH_ASKPASS CURL_CA_BUNDLE \
    http_proxy https_proxy all_proxy no_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY NO_PROXY SSL_CERT_FILE SSL_CERT_DIR; do
    [ -z "$(lget $nm)" ] || d "launchd sets $nm (value not shown): it overrides or hides git config"
done
lh=$(lget HOME); [ -z "$lh" ] || [ "$lh" = "$GH" ] || d "launchd sets HOME to something other than $GH (value not shown): git reads another home's config"
lc=$(lget GIT_CONFIG_COUNT)
case $lc in '' | *[!0-9]* | ?????*) d "launchd's GIT_CONFIG_COUNT is unset or not a plain number (value not shown): core.hooksPath is not forced"; lc=-1 ;; esac
SCAN=$ROOT/ggshield-prepush-scan
if [ "$lc" -eq 0 ]; then d "launchd's GIT_CONFIG_COUNT is 0: core.hooksPath is not forced"
elif [ "$lc" -lt 0 ]; then :
elif [ "$lc" -gt 50 ]; then d "launchd's GIT_CONFIG_COUNT is $lc (over 50)"
else
    [ "$lc" -eq 5 ] || d "launchd's GIT_CONFIG_COUNT is $lc, not 5: exactly core.hooksPath, hook.ggscan.command, hook.ggscan.event, hook.ggscan.enabled and hook.pre-push.enabled are forced"
    # the forced values go to git through a 0600 file that sh sources, never on an argv (ps shows argv to every user). EF also turns the
    # global and system config off (section 3's proof); FEF holds the forced entries alone, for section 4's reads of the real config files.
    EF=$(mktemp "$STATE/forced.XXXXXX") || die "cannot make a temp file in $STATE"
    FEF=$(mktemp "$STATE/forcedonly.XXXXXX") || die "cannot make a temp file in $STATE"
    echo "export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_COUNT=$lc" > "$EF"
    echo "export GIT_CONFIG_COUNT=$lc" > "$FEF"
    i=0; nhp=0; nhc=0; nhe=0; nha=0; nhq=0
    while [ "$i" -lt "$lc" ]; do
        k=$(lget "GIT_CONFIG_KEY_$i"); v=$(lget "GIT_CONFIG_VALUE_$i")
        kl=$(printf %s "$k" | tr 'A-Z' 'a-z')
        case $kl in
        core.hookspath) nhp=$((nhp + 1)); [ "$v" = "$ROOT" ] || d "launchd GIT_CONFIG_KEY_$i is core.hooksPath, value '$(cap "$v")', not $ROOT" ;;
        hook.ggscan.command) nhc=$((nhc + 1)); [ "$v" = "$SCAN" ] || d "launchd GIT_CONFIG_KEY_$i is hook.ggscan.command, value is not $SCAN (value not shown)" ;;
        hook.ggscan.event) nhe=$((nhe + 1)); [ "$v" = pre-push ] || d "launchd GIT_CONFIG_KEY_$i is hook.ggscan.event, value is not pre-push (value not shown)" ;;
        hook.ggscan.enabled) nha=$((nha + 1)); [ "$v" = true ] || d "launchd GIT_CONFIG_KEY_$i is hook.ggscan.enabled, value is not true (value not shown)" ;;
        hook.pre-push.enabled) nhq=$((nhq + 1)); [ "$v" = true ] || d "launchd GIT_CONFIG_KEY_$i is hook.pre-push.enabled, value is not true (value not shown)" ;;
        *) d "launchd GIT_CONFIG_KEY_$i is $(kshow "$k"), value not shown" ;;
        esac
        { printf 'export GIT_CONFIG_KEY_%s=' "$i"; shq "$k"; printf '\nexport GIT_CONFIG_VALUE_%s=' "$i"; shq "$v"; echo; } | tee -a "$EF" >> "$FEF"
        i=$((i + 1))
    done
    [ "$nhp" -eq 1 ] || d "launchd forces core.hooksPath $nhp times, not once"
    [ "$nhc" -eq 1 ] || d "launchd forces hook.ggscan.command $nhc times, not once (value not shown)"
    [ "$nhe" -eq 1 ] || d "launchd forces hook.ggscan.event $nhe times, not once"
    [ "$nha" -eq 1 ] || d "launchd forces hook.ggscan.enabled $nha times, not once"
    [ "$nhq" -eq 1 ] || d "launchd forces hook.pre-push.enabled $nhq times, not once"
    got=$(cd / && to 20 /usr/bin/env -i HOME="$GH" PATH=/usr/bin:/bin /bin/sh -c '. "$1" && exec /usr/bin/git config --get core.hooksPath' sh "$EF" </dev/null 2>/dev/null)
    [ "$got" = "$ROOT" ] || d "git with launchd's forced environment resolves core.hooksPath to '$(cap "$got")', not $ROOT"
    got=$(cd / && to 20 /usr/bin/env -i HOME="$GH" PATH=/usr/bin:/bin /bin/sh -c '. "$1" && exec /usr/bin/git config --get-all hook.ggscan.command | tr "\n" "|"' sh "$EF" </dev/null 2>/dev/null)
    [ "$got" = "$SCAN|" ] || d "git with launchd's forced environment resolves hook.ggscan.command to something other than $SCAN (value not shown)"
    for hk in "hook.ggscan.event pre-push" "hook.ggscan.enabled true" "hook.pre-push.enabled true"; do
        got=$(cd / && to 20 /usr/bin/env -i HOME="$GH" PATH=/usr/bin:/bin /bin/sh -c '. "$1" && exec /usr/bin/git config --get-all "$2" | tr "\n" "|"' sh "$EF" "${hk% *}" </dev/null 2>/dev/null)
        [ "$got" = "${hk#* }|" ] || d "git with launchd's forced environment resolves ${hk% *} to something other than ${hk#* } (value not shown)"
    done
    rm -f "$EF"; EF=
fi
# What a zsh does to git's config. It starts with NOTHING but HOME, PATH and TERM=dumb, twice: `zsh -c` (/etc/zshenv and ~/.zshenv) and
# `zsh -l -i -c` (also .zprofile, .zshrc, .zlogin and a ZDOTDIR set from .zshenv). Each run reports (names only, never values; every report
# line starts with @@P@@ so a start-up banner is harmless): what `git` means in that shell (`whence -w git` must be "command", `whence -p git`
# one of the known git paths: a function, an alias or a PATH entry in front of the real git can add -c hook.ggscan.enabled=false), every GIT_* /
# XDG_* variable, HOME, and git's COMMAND-scope keys (what GIT_CONFIG_COUNT/KEY/VALUE and GIT_CONFIG_PARAMETERS set). Exactly GIT_CONFIG_COUNT,
# GIT_CONFIG_KEY_0..4, GIT_CONFIG_VALUE_0..4 and the five keys of section 3 are allowed (the command's value is compared
# in the probe's report and never printed): anything else (a second forced key, GIT_CONFIG_GLOBAL,
# GIT_CONFIG_PARAMETERS, XDG_CONFIG_HOME, another HOME) can turn ggscan off with no other sign (`git hook list` still prints a hook disabled
# through -c or GIT_CONFIG_*). A run that times out (20 s, then KILL 5 s later: zsh -i ignores TERM) is retried once with 60 s; if that times out too it is ONE
# finding "probe inconclusive: timed out (load N)" and none of that probe's other checks run (never clean). A run that exits non-zero or does not
# reach its last line is a finding, never clean. Every report line starts with @@P<16 random hex digits>@@ (new each run, so a start-up file cannot print a
# ready-made report) and each of HP, WHENCEW, WHENCEP, HOMEV, XDGV must appear exactly once.
NONCE=$(od -An -N8 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n'); [ ${#NONCE} -eq 16 ] || die "cannot make a random marker for the zsh probe"
ZS0=$(cat <<'ZSEOF'
cd / || exit 3
echo "@@P@@WHENCEW=$(whence -w git)"
echo "@@P@@WHENCEP=$(whence -p git)"
echo "@@P@@HOMEV=$HOME"
echo "@@P@@CAS=${GIT_SSL_CAINFO+set}"
if [ -n "${GIT_SSL_CAINFO+set}" ]; then if [ "${GIT_SSL_CAINFO#*$'\n'}" = "$GIT_SSL_CAINFO" ]; then echo "@@P@@CAV=$GIT_SSL_CAINFO"; else echo "@@P@@CAV=!newline"; fi; fi
px=missing
if [ -n "${HTTPS_PROXY+set}" ]; then
  px=form; ps=$HTTPS_PROXY; pr=${ps#http://gitguardian}; hp=${pr##*@}; pre=${pr%"@$hp"}
  if [ "${ps#*$'\n'}" = "$ps" ] && [ "$pr" != "$ps" ] && [ "$pre@$hp" = "$pr" ] && printf '%s\n' "$pre" | /usr/bin/grep -Eq '^$|^:[A-Za-z0-9._~%!$&*+,;=-]*$' && printf '%s\n' "$hp" | /usr/bin/grep -Eq '^127\.0\.0\.1:[0-9]{1,5}/?$|^\[::1\]:[0-9]{1,5}/?$'; then px=ok; fi
  [ "$px" != ok ] || [ -z "${https_proxy+set}" ] || [ "$https_proxy" = "$HTTPS_PROXY" ] || px=case
fi
echo "@@P@@PXV=$px"
echo "@@P@@XDGV=${XDG_CONFIG_HOME+set}"
/usr/bin/env | /usr/bin/sed 's/=.*//' | /usr/bin/grep -E '^(GIT_|XDG_|GGSHIELD_|DEVELOPER_DIR$|SDKROOT$|TOOLCHAINS$)' | /usr/bin/sed 's/^/@@P@@ENV /'
echo "@@P@@HP=$(GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 /usr/bin/git config --get core.hooksPath)"
echo "@@P@@HC=$(GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 /usr/bin/git config --get-all hook.ggscan.command | /usr/bin/tr '\n' '|')"
echo "@@P@@HE=$(GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 /usr/bin/git config --get-all hook.ggscan.event | /usr/bin/tr '\n' '|')"
echo "@@P@@HA=$(GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 /usr/bin/git config --get-all hook.ggscan.enabled | /usr/bin/tr '\n' '|')"
echo "@@P@@HQ=$(GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 /usr/bin/git config --get-all hook.pre-push.enabled | /usr/bin/tr '\n' '|')"
GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 /usr/bin/git config --list --show-scope --name-only | /usr/bin/grep '^command' | /usr/bin/sed 's/^command[[:space:]]*/@@P@@CMD /'
echo "@@P@@KVH=$(/usr/bin/env | /usr/bin/grep -E '^GIT_CONFIG_(COUNT|KEY_[0-9]+|VALUE_[0-9]+)=' | /usr/bin/awk '/^GIT_CONFIG_KEY_/{print "GIT_CONFIG_KEY_" tolower(substr($0, 16)); next} {print}' | LC_ALL=C /usr/bin/sort | /usr/bin/shasum -a 256 | /usr/bin/cut -d' ' -f1)"
GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 /usr/bin/git config --list >/dev/null 2>&1; echo "@@P@@GITRC=$?"
echo "@@P@@DONE"
exit 0
ZSEOF
)
KVWANT=$(printf '%s\n' "GIT_CONFIG_COUNT=5" "GIT_CONFIG_KEY_0=core.hookspath" "GIT_CONFIG_VALUE_0=$ROOT" "GIT_CONFIG_KEY_1=hook.ggscan.command" "GIT_CONFIG_VALUE_1=$SCAN" "GIT_CONFIG_KEY_2=hook.ggscan.event" "GIT_CONFIG_VALUE_2=pre-push" "GIT_CONFIG_KEY_3=hook.ggscan.enabled" "GIT_CONFIG_VALUE_3=true" "GIT_CONFIG_KEY_4=hook.pre-push.enabled" "GIT_CONFIG_VALUE_4=true" | LC_ALL=C sort | shasum -a 256 | cut -d' ' -f1)
ZENVX= # extra environment words for the next probe (the scrubbed-launcher probe sets them)
ZS=$(printf '%s\n' "$ZS0" | sed "s/@@P@@/@@P${NONCE}@@/g") # every report line carries this run's random marker: a start-up file cannot print a ready-made clean report
# Round 32 (9 Dec 2026, security's ruling on runcove-0cn27.256.7): GitGuardian's `vault init` exports GIT_SSL_CAINFO, so git trusts the vault's local proxy. That one
# name is allowed in a zsh probe only when ALL hold: (a) its path is absolute, has no `.`/`..`/empty part, and its real path is a regular file directly in
# $GH/Library/Application Support/com.gitguardian.desktop/ or exactly $GH/.cache/gitguardian-shell-ca.pem (no folder on the way a symlink; a symlink file must
# stay inside that folder); (b) the SAME probe's HTTPS_PROXY is http://gitguardian[:password]@127.0.0.1:PORT or [::1]:PORT (the probe judges it and reports only
# ok/form/missing/case: the proxy value never leaves the probe, so it cannot be printed here), and a lower-case https_proxy, when set, equals it
# (else `case`). HOME is $GH, never the probe's. Everything else GIT_SSL_*/GIT_PROXY_* stays a finding. A path proves nothing about the file's contents.
ca_check() { # VALUE PXV: sets CAWHY (empty = allowed) and CACLASS (vault bundle | vault copy | other); prints nothing
    ca_v=$1; ca_asd="$GH/Library/Application Support/com.gitguardian.desktop"; ca_cc="$GH/.cache/gitguardian-shell-ca.pem"; CAWHY=; CACLASS=other
    case $ca_v in "$ca_asd"/*) CACLASS="vault bundle" ;; "$ca_cc") CACLASS="vault copy" ;; esac
    [ "$ca_v" != '!newline' ] || { CAWHY="the value holds a newline"; return; }
    case $ca_v in /*) ;; *) CAWHY="the path is not absolute"; return ;; esac
    case "$ca_v/" in */../* | */./* | *//*) CAWHY="the path has a '.', '..' or empty part"; return ;; esac
    [ "$CACLASS" != other ] || { CAWHY="the path is neither in the GitGuardian app support folder nor the vault's copy"; return; }
    if [ "$CACLASS" = "vault copy" ]; then
        ca_dir=$GH/.cache; { [ ! -L "$GH/.cache" ] && [ -d "$GH/.cache" ]; } || { CAWHY="a folder on the way is a symlink or missing"; return; }
    else
        ca_dir=$ca_asd
        for ca_p in "$GH/Library" "$GH/Library/Application Support" "$ca_asd"; do
            { [ ! -L "$ca_p" ] && [ -d "$ca_p" ]; } || { CAWHY="a folder on the way is a symlink or missing"; return; }
        done
    fi
    [ -e "$ca_v" ] || [ -L "$ca_v" ] || { CAWHY="the file does not exist"; return; }
    ca_f=$ca_v; ca_n=0
    while [ -L "$ca_f" ]; do
        ca_n=$((ca_n + 1)); [ "$ca_n" -le 8 ] || { CAWHY="too many symlinks"; return; }
        ca_t=$(/usr/bin/readlink "$ca_f"); case $ca_t in /*) ca_f=$ca_t ;; *) ca_f=$(dirname "$ca_f")/$ca_t ;; esac
    done
    [ -f "$ca_f" ] || { CAWHY="the real path is not a regular file"; return; }
    ca_rd=$(cd -P "$(dirname "$ca_f")" 2>/dev/null && pwd -P); ca_ad=$(cd -P "$ca_dir" 2>/dev/null && pwd -P)
    [ -n "$ca_rd" ] && [ "$ca_rd" = "$ca_ad" ] || { CAWHY="the real path leaves the folder (a symlink out of it)"; return; }
    [ "$CACLASS" != "vault copy" ] || [ "$(basename "$ca_f")" = gitguardian-shell-ca.pem ] || { CAWHY="the real path is not exactly the vault's copy"; return; }
    case $2 in
    ok) ;;
    missing) CAWHY="the same shell has no HTTPS_PROXY" ;;
    case) CAWHY="https_proxy (lower case) is set and differs from HTTPS_PROXY" ;;
    *) CAWHY="HTTPS_PROXY is not http://gitguardian[:password]@127.0.0.1:PORT (or [::1]:PORT)" ;;
    esac
}
zprobe() { # LABEL [zsh options before -c]
    lab=$1; shift
    # Round 6 (security): the probe's output goes to a FILE, never a pipe. A start-up file that leaves a background child (`nohup sleep 600 &`) holds a pipe's
    # write end open, so a $(...) read would wait for that child; with a file the read ends when zsh does. (The child itself is not killed: it is the user's.)
    : > "$ZF" || die "cannot write the zsh probe's temp file"
    (cd / && to "$ZB1" /usr/bin/env -i HOME="$GH" PATH=/usr/bin:/bin TERM=dumb $ZENVX /bin/zsh "$@" -c "$ZS" </dev/null >"$ZF" 2>/dev/null); zrc=$?; zout=$(cat "$ZF")
    if [ "$zrc" -eq 124 ] || [ "$zrc" -eq 137 ]; then # a timeout is retried once with a longer budget (a loaded Mac is slow, not drifted)
        : > "$ZF"; (cd / && to "$ZB2" /usr/bin/env -i HOME="$GH" PATH=/usr/bin:/bin TERM=dumb $ZENVX /bin/zsh "$@" -c "$ZS" </dev/null >"$ZF" 2>/dev/null); zrc=$?; zout=$(cat "$ZF")
        if [ "$zrc" -eq 124 ] || [ "$zrc" -eq 137 ]; then # still no answer: ONE finding of its own, no other check of this probe, never clean
            d "zsh $lab probe inconclusive: timed out (load $(sysctl -n vm.loadavg 2>/dev/null | awk '{print $2}'))"
            return
        fi
    fi
    [ "$zrc" -eq 0 ] || d "zsh $lab: the probe exited $zrc (never read as clean)"
    zl() { printf '%s\n' "$zout" | sed -n "s/^@@P${NONCE}@@$1//p"; }
    [ "$(printf '%s\n' "$zout" | grep -cx "@@P${NONCE}@@DONE")" = 1 ] || d "zsh $lab: the probe did not reach its last line exactly once"
    for zk in HP= HC= HE= HA= HQ= WHENCEW= WHENCEP= HOMEV= XDGV= KVH= GITRC= CAS= PXV=; do
        [ "$(zl "$zk" | wc -l | tr -d ' ')" = 1 ] || d "zsh $lab: the probe reported ${zk%=} $(zl "$zk" | wc -l | tr -d ' ') times, not once (a start-up file may be faking its output)"
    done
    got=$(zl 'HP=' | head -n 1)
    [ "$got" = "$ROOT" ] || d "zsh $lab (reads $GH/.zshenv): core.hooksPath resolves to '$(cap "$got")', not $ROOT"
    [ "$(zl 'HC=' | head -n 1)" = "$SCAN|" ] || d "zsh $lab (reads $GH/.zshenv): hook.ggscan.command is not forced to exactly $SCAN (value not shown)"
    [ "$(zl 'HE=' | head -n 1)" = "pre-push|" ] || d "zsh $lab (reads $GH/.zshenv): hook.ggscan.event is not forced to exactly pre-push (value not shown)"
    [ "$(zl 'HA=' | head -n 1)" = "true|" ] || d "zsh $lab (reads $GH/.zshenv): hook.ggscan.enabled is not forced to exactly true (value not shown)"
    [ "$(zl 'HQ=' | head -n 1)" = "true|" ] || d "zsh $lab (reads $GH/.zshenv): hook.pre-push.enabled is not forced to exactly true (value not shown)"
    [ "$(zl 'KVH=' | head -n 1)" = "$KVWANT" ] || d "zsh $lab (reads $GH/.zshenv): GIT_CONFIG_COUNT/KEY/VALUE are not exactly the five forced entries (count 5, core.hooksPath, hook.ggscan.command, event, enabled, hook.pre-push.enabled, in that order; values not shown)"
    [ "$(zl 'GITRC=' | head -n 1)" = 0 ] || d "zsh $lab (reads $GH/.zshenv): git does not work there (git config --list exits $(cap "$(zl 'GITRC=' | head -n 1)"))"
    [ "$(zl 'WHENCEW=' | head -n 1)" = "git: command" ] || d "zsh $lab: git is not a plain command there ($(cap "$(zl 'WHENCEW=' | head -n 1)")): a function or alias can add -c options"
    wp=$(zl 'WHENCEP=' | head -n 1); okp=0
    for g in $GITS; do [ "$wp" = "$g" ] && okp=1; done
    [ "$TEST" -eq 1 ] && [ "$wp" = /usr/bin/git ] && okp=1 # test mode only: the scratch GITS are wrappers, but a zsh there still finds the real git
    [ "$okp" -eq 1 ] || d "zsh $lab: git resolves to $(cap "$wp"), not one of the known git paths"
    [ "$(zl 'HOMEV=' | head -n 1)" = "$GH" ] || d "zsh $lab: the start-up files change HOME (value not shown)"
    [ "$(zl 'XDGV=' | head -n 1)" != set ] || d "zsh $lab: the start-up files set XDG_CONFIG_HOME (value not shown)"
    if [ "$(zl 'CAS=' | head -n 1)" = set ]; then
        [ "$(zl 'CAV=' | wc -l | tr -d ' ')" = 1 ] || d "zsh $lab: the probe reported CAV $(zl 'CAV=' | wc -l | tr -d ' ') times, not once (a start-up file may be faking its output)"
        ca_check "$(zl 'CAV=' | head -n 1)" "$(zl 'PXV=' | head -n 1)"
        [ -z "$CAWHY" ] || d "zsh $lab: the start-up files export GIT_SSL_CAINFO and it is not allowed: $CAWHY (value not shown; it names a file of class: $CACLASS; a path proves nothing about that file's contents; allowed is GitGuardian's vault init export: a file in its app support folder or ~/.cache/gitguardian-shell-ca.pem, with the same shell's HTTPS_PROXY on loopback as user gitguardian)"
    fi
    zl 'ENV ' | while read -r nm; do
        [ "$nm" != GIT_SSL_CAINFO ] || continue # judged above: allowed, or its own finding
        case $nm in GIT_CONFIG_COUNT | GIT_CONFIG_KEY_[0-4] | GIT_CONFIG_VALUE_[0-4]) ;; *) if okname "$nm"; then d "zsh $lab: the start-up files export $nm (value not shown)"; else d "zsh $lab: the start-up files export a variable with an odd name"; fi ;; esac
    done
    zl 'CMD ' | while read -r k; do
        case $(printf %s "$k" | tr 'A-Z' 'a-z') in core.hookspath | hook.ggscan.command | hook.ggscan.event | hook.ggscan.enabled | hook.pre-push.enabled) ;; *) d "zsh $lab: the start-up files set the git config key $(kshow "$k") (value not shown)" ;; esac
    done
}
ZB1=20; ZB2=60; [ "$TEST" -eq 1 ] && { ZB1=${GGDRIFT_ZB1:-20}; ZB2=${GGDRIFT_ZB2:-60}; } # test mode only: shorter budgets
[ "$LSHELL" = /bin/zsh ] || d "the login shell is '$(cap "$LSHELL")', not /bin/zsh: the zsh probes below do not describe the shell that starts git"
zprobe "-c"
zprobe "-l -i -c" -l -i
# row 6: what quarterdeck's launcher hands a session (names containing KEY dropped): COUNT and the five VALUEs, no KEYs
ZENVX="GIT_CONFIG_COUNT=5 GIT_CONFIG_VALUE_0=$ROOT GIT_CONFIG_VALUE_1=$SCAN GIT_CONFIG_VALUE_2=pre-push GIT_CONFIG_VALUE_3=true GIT_CONFIG_VALUE_4=true"
zprobe "scrubbed-launcher -c"
ZENVX=
grep -Fq "\"$ROOT\"" "$PLIST" 2>/dev/null || d "$PLIST does not name $ROOT"
grep -Fq "setenv GIT_CONFIG_COUNT 5;" "$PLIST" 2>/dev/null || d "$PLIST does not set GIT_CONFIG_COUNT 5"
grep -Fq "setenv GIT_CONFIG_KEY_1 hook.ggscan.command;" "$PLIST" 2>/dev/null || d "$PLIST does not set GIT_CONFIG_KEY_1 to hook.ggscan.command"
grep -Fq "setenv GIT_CONFIG_VALUE_1 \"$SCAN\"" "$PLIST" 2>/dev/null || d "$PLIST does not set GIT_CONFIG_VALUE_1 to $SCAN"
grep -Fq "setenv GIT_CONFIG_KEY_2 hook.ggscan.event; /bin/launchctl setenv GIT_CONFIG_VALUE_2 pre-push;" "$PLIST" 2>/dev/null || d "$PLIST does not set GIT_CONFIG_KEY_2/VALUE_2 to hook.ggscan.event pre-push"
grep -Fq "setenv GIT_CONFIG_KEY_3 hook.ggscan.enabled; /bin/launchctl setenv GIT_CONFIG_VALUE_3 true;" "$PLIST" 2>/dev/null || d "$PLIST does not set GIT_CONFIG_KEY_3/VALUE_3 to hook.ggscan.enabled true"
grep -Fq "setenv GIT_CONFIG_KEY_4 hook.pre-push.enabled; /bin/launchctl setenv GIT_CONFIG_VALUE_4 true<" "$PLIST" 2>/dev/null || d "$PLIST does not set GIT_CONFIG_KEY_4/VALUE_4 to hook.pre-push.enabled true"

# The files git reads, each followed through every include / includeIf path whatever its condition (the check runs from /, so a condition
# that depends on the repo is never evaluated here), to git's own depth of 10, with a list of the files on the way (a loop is a finding).
# Every file (git's global / system / XDG files too) is read for git ALIASES that could bypass the hook: any alias.* whose value starts
# with `!`, has a word -c..., --config-env..., --no-verify... or -n..., or contains hook.* / hooksPath is a finding (name masked, value never
# shown). Every file below the top ones is also read for hook.ggscan.* and core.hooksPath. Git's exit code is kept for each read: 0 and 1
# (no match) are normal, anything else (128 for `~nosuchuser/x`, a timeout) is a finding. A missing or unreadable file is a finding.
# "~/" is the user's home; a relative path is relative to the file that names it; `~user/` and `%(prefix)/` cannot be expanded here: a finding.
# Each function has a subshell body, so a recursive call cannot overwrite its caller's variables.
gcfg() { _g=$1; shift; (cd / && to 20 /usr/bin/env -i HOME="$GH" "$_g" "$@" </dev/null 2>/dev/null); } # GIT ARGS: git with a clean environment
badalias() { # VALUE: can this alias value switch the hook off or skip it?
    case $1 in '!'*) return 0 ;; esac
    case $(printf %s "$1" | tr 'A-Z' 'a-z') in *hookspath* | *hook.*) return 0 ;; esac
    # quotes and backslashes are dropped first ("--no-verify", --no-ver\ify and '-c' are the same words to git's alias splitter), and
    # --no-v is a prefix, since git accepts any unambiguous abbreviation of a long option (`push --no-veri` is `push --no-verify`)
    # a carriage return parts words for git's splitter as a space does (round 34, checked on git 2.54 and 2.56; form feed and vertical tab do not)
    for w in $(printf %s "$1" | tr -d '"'"'"'\\' | tr '\r' ' '); do case $w in -c* | --config-env* | --no-v* | -n*) return 0 ;; esac; done
    return 1
}
incfile() ( # FILE DEPTH GIT CHAIN TOP: read FILE (TOP=1: a file git itself reads, so only aliases and includes), then the files it names
    f=$1; dep=$2; gg=$3; chain=$4; top=$5
    set -f
    if [ ! -r "$f" ] || [ ! -f "$f" ]; then d "$gg: the included file $(cap "$f") is missing or unreadable"; return; fi
    if printf '%s\n' "$chain" | grep -Fxq -- "$f"; then d "$gg: the included file $(cap "$f") includes itself (a loop)"; return; fi
    echo x >> "$INCN"
    [ "$(wc -l < "$INCN" | tr -d ' ')" -le 200 ] || { d "$gg: more than 200 included files: not all read"; return; }
    chain="$chain
$f"
    # round 29: install.sh puts `[include] path = /etc/gitconfig` in each Homebrew git's system config, and that ROOT-OWNED file (this exact path only) holds the
    # config hook (hook.ggscan.event and .command, which the user cannot change): there only hook.ggscan.* other than those two, and core.hooksPath, are findings.
    # Any other included file, and /etc/gitconfig when it is not root-owned, keeps the strict check.
    etcok=0
    if [ "$f" = "$ETCGC" ]; then
        if [ "$TEST" -eq 1 ]; then [ "$f" != "$UO" ] && etcok=1; else [ "$(stat -f %u "$f" 2>/dev/null)" = 0 ] && etcok=1; fi
    fi
    # round 30: a repo's own config can switch the scan off with hook.pre-push.enabled=false or hook.ggscan.enabled=false, and only the forced environment outvotes that:
    # in any file git reads (the user's global and the system ones too), hook.ggscan.enabled that is false (or not a boolean) and any hook.pre-push.* key is a finding.
    o=$(gcfg "$gg" config --file "$f" --no-includes --name-only --get-regexp '^hook\.pre-push\.'); rc=$?
    case $rc in
    0) d "$gg: $(cap "$f") sets a hook.pre-push.* key (it can switch every pre-push hook off; value not shown)" ;;
    1) ;;
    *) d "$gg: git could not read hook.pre-push.* in $(cap "$f") (exit $rc)" ;;
    esac
    o=$(gcfg "$gg" config --file "$f" --no-includes --type=bool --get-all hook.ggscan.enabled); rc=$?
    case $rc in
    0) printf '%s\n' "$o" | grep -Fxq false && d "$gg: $(cap "$f") sets hook.ggscan.enabled to false (it can switch the scan off)" ;;
    1) ;;
    *) d "$gg: $(cap "$f") sets hook.ggscan.enabled to something git cannot read as true or false (exit $rc)" ;;
    esac
    # round 31 (security's FIX_THEN_SHIP on round 30): an EMPTY hook.ggscan.event resets git's event list for the key (measured 11 Dec 2026, Homebrew git 2.56.1 and Apple Git 2.54.0: with the
    # event and the command in the system file, an `event =` in ~/.gitconfig makes `git hook list pre-push` say "no hooks found"), and a git with no forced environment then runs no scan. In a
    # top-level file (global, XDG, system) that is not the root-owned /etc/gitconfig, any hook.ggscan.event value that is not exactly pre-push (empty, or an extra event) is a finding.
    if [ "$top" -eq 1 ] && [ "$etcok" -eq 0 ]; then
        gcfg "$gg" config --file "$f" --no-includes --get-all hook.ggscan.event >/dev/null; rc=$?
        # -z and NUL turned to "|": $(...) would drop a trailing empty value (`event =` last in the file), which is the case to catch
        [ "$rc" -ne 0 ] || o=$(gcfg "$gg" config --file "$f" --no-includes --get-all -z hook.ggscan.event | tr '\000' '|' | sed 's/pre-push|//g')
        case $rc in
        0) [ -z "$o" ] || d "$gg: $(cap "$f") sets hook.ggscan.event to an empty or another value (an empty one switches the config hook off for a git with no forced environment; value not shown)" ;;
        1) ;;
        *) d "$gg: git could not read hook.ggscan.event in $(cap "$f") (exit $rc)" ;;
        esac
    fi
    if [ "$top" -eq 0 ] && [ "$etcok" -eq 1 ]; then
        o=$(gcfg "$gg" config --file "$f" --no-includes --name-only --get-regexp '^(hook\.ggscan\.|core\.hookspath$)'); rc=$?
        case $rc in
        0) o=$(printf '%s\n' "$o" | grep -v -x -e 'hook\.ggscan\.event' -e 'hook\.ggscan\.command')
           [ -z "$o" ] || d "$gg: the root-owned included file $(cap "$f") sets hook.ggscan.* other than the event and the command, or core.hooksPath (value not shown)" ;;
        1) d "$gg: the included file $(cap "$f") holds neither hook.ggscan.event nor hook.ggscan.command (round 30): with no forced environment this git runs no config hook" ;;
        *) d "$gg: git could not read the included file $(cap "$f") (exit $rc)" ;;
        esac
    elif [ "$top" -eq 0 ]; then
        o=$(gcfg "$gg" config --file "$f" --no-includes --name-only --get-regexp '^(hook\.ggscan\.|core\.hookspath$)'); rc=$?
        case $rc in
        0) d "$gg: the included file $(cap "$f") sets hook.ggscan.* or core.hooksPath (value not shown)" ;;
        1) ;;
        *) d "$gg: git could not read the included file $(cap "$f") (exit $rc)" ;;
        esac
    fi
    o=$(gcfg "$gg" config --file "$f" --no-includes --get-regexp '^alias\.'); rc=$?
    case $rc in 0 | 1) ;; *) d "$gg: git could not read the aliases of $(cap "$f") (exit $rc)" ;; esac
    an=; hit=
    while IFS= read -r l; do
        case $l in alias.*) an=${l%% *}; hit=; case $l in *' '*) av=${l#* } ;; *) av= ;; esac ;; *) av=$l ;; esac
        [ -z "$hit" ] || continue
        if badalias "$av"; then hit=1; d "$gg: $(cap "$f") defines the git alias $(kshow "$an"), which can switch a hook off or skip it (value not shown)"; fi
    done <<ALEOF
$o
ALEOF
    o=$(gcfg "$gg" config --file "$f" --no-includes --name-only --get-regexp '^include(if\..*)?\.path$'); rc=$?
    case $rc in 0) ;; 1) return ;; *) d "$gg: git could not read the includes of $(cap "$f") (exit $rc)"; return ;; esac
    [ "$dep" -lt 10 ] || { d "$gg: $(cap "$f") is 10 includes deep and names another: git itself refuses that"; return; }
    ks=$(printf '%s\n' "$o" | sort -u)
    while IFS= read -r k; do
        [ -n "$k" ] || continue
        vs=$(gcfg "$gg" config --file "$f" --no-includes --get-all "$k"); rc=$?
        [ "$rc" -eq 0 ] || { d "$gg: git could not read an include path of $(cap "$f") (exit $rc)"; continue; }
        # a value holding a newline would be split into two paths by the line loop below and so escape the walk: read the same key with -z
        # (one NUL per value) and compare the count with the lines seen; a difference is a finding and the key's values are not followed
        nz=$(gcfg "$gg" config --file "$f" --no-includes --get-all -z "$k" | tr -cd '\000' | wc -c | tr -d ' ')
        nlines=$(printf '%s\n' "$vs" | wc -l | tr -d ' ')
        if [ "$nz" != "$nlines" ]; then d "$gg: an include path in $(cap "$f") holds a newline (or could not be counted): the walk cannot follow it"; continue; fi
        while IFS= read -r v; do
            case $v in
            '') continue ;;
            /*) ;;
            '~/'*) v=$GH/${v#'~/'} ;;
            '~'* | '%('*) d "$gg: an include path in $(cap "$f") cannot be expanded here ($(cap "$v"))"; continue ;;
            *) v=$(dirname "$f")/$v ;;
            esac
            incfile "$v" $((dep + 1)) "$gg" "$chain" 0
        done <<VLEOF
$vs
VLEOF
    done <<KLEOF
$ks
KLEOF
)
incscan() ( # GIT: every file this git reads (global, system, XDG: from the origin of each key), then what they include
    : > "$INCN" || { d "$1: cannot reset the include counter"; return; }
    o=$(gcfg "$1" config --no-includes --show-origin --name-only --list); rc=$?
    case $rc in 0 | 1) ;; *) d "$1: git could not list its config files (exit $rc)"; return ;; esac
    fl=$(printf '%s\n' "$o" | awk -F'\t' '$1 ~ /^file:/ {print substr($1, 6)}' | sort -u)
    while IFS= read -r of; do
        [ -n "$of" ] || continue
        incfile "$of" 0 "$1" "" 1
    done <<FLEOF
$fl
FLEOF
)

# ---- 4: the config hook, read by each git with a clean environment (includes followed)
TAB=$(printf '\t')
# `git hook list` outside a repository ignores a command that is only in GIT_CONFIG_* (measured 5 Dec 2026, Apple Git 2.54: "fatal: hook.ggscan.command
# must be configured"), so it runs inside an empty scratch repository of our own (no templates, no hooks) in the state folder
RP=$(mktemp -d "$STATE/repo.XXXXXX") || die "cannot make a temp folder in $STATE"
(cd / && to 20 /usr/bin/env -i HOME="$GH" /usr/bin/git init -q --template= "$RP" </dev/null >/dev/null 2>&1) || d "cannot make the scratch repository for git hook list"
# round 2 (5 Dec 2026): a second scratch repository whose own .git/config is hostile: it tries to switch the scan off or elsewhere. The forced
# entries come after every file, so each key must still answer the forced value and `git hook list pre-push` must still list plain `ggscan`.
RH=$(mktemp -d "$STATE/hostile.XXXXXX") || die "cannot make a temp folder in $STATE"
if (cd / && to 20 /usr/bin/env -i HOME="$GH" /usr/bin/git init -q --template= "$RH" </dev/null >/dev/null 2>&1); then
    printf '[core]\n\thooksPath = /nonexistent-hostile\n[hook "ggscan"]\n\tenabled = false\n\tevent =\n\tcommand = /usr/bin/false\n[hook "pre-push"]\n\tenabled = false\n' >> "$RH/.git/config" || d "cannot write the hostile scratch repository's config"
else
    d "cannot make the hostile scratch repository"
fi
for g in $GITS; do
    [ -x "$g" ] || continue
    # git as a process started from launchd's environment reads it: clean environment, plus the forced entries (none when launchd's are unusable)
    c() { (cd / && to 20 /usr/bin/env -i HOME="$GH" /bin/sh -c '[ -z "$1" ] || . "$1" || exit 1; shift; exec "$@"' sh "$FEF" "$g" "$@" </dev/null 2>/dev/null); }
    # core.hooksPath in the FILES (clean environment, nothing forced): a process that has lost the forced environment still gets the right folder
    hp=$(cd / && to 20 /usr/bin/env -i HOME="$GH" "$g" config --includes --get core.hooksPath </dev/null 2>/dev/null)
    [ "$hp" = "$ROOT" ] || d "$g: the effective core.hooksPath (includes followed) is '$(cap "$hp")', not $ROOT"
    (cd "$RP" && to 20 /usr/bin/env -i HOME="$GH" /bin/sh -c '[ -z "$1" ] || . "$1" || exit 1; shift; exec "$@"' sh "$FEF" "$g" hook list pre-push </dev/null 2>/dev/null) | grep -Fxq ggscan || d "$g: git hook list pre-push does not list ggscan (absent or disabled)"
    if [ -n "$FEF" ]; then
        hh() { (cd "$RH" && to 20 /usr/bin/env -i HOME="$GH" /bin/sh -c '. "$1" || exit 1; shift; exec "$@"' sh "$FEF" "$g" "$@" </dev/null 2>/dev/null); }
        for hk in "core.hooksPath $ROOT" "hook.ggscan.command $SCAN" "hook.ggscan.event pre-push" "hook.ggscan.enabled true" "hook.pre-push.enabled true"; do
            got=$(hh config --get "${hk% *}")
            [ "$got" = "${hk#* }" ] || d "$g: in a repository whose own .git/config sets hostile values, ${hk% *} does not resolve to the forced value (value not shown): a repo can override it"
        done
        hh hook list pre-push | grep -Fxq ggscan || d "$g: in a repository whose own .git/config sets hostile values (enabled=false, empty event), git hook list pre-push does not list ggscan: a repo can switch the scan off"
    fi
    incscan "$g"
    # round 30 (security's FIX_THEN_SHIP on round 29): with NO forced environment and no home, each git must read hook.ggscan.event (pre-push) and hook.ggscan.command (the scan)
    # exactly once, both from the root-owned $ETCGC. A Homebrew-type git with no include of it, an /etc/gitconfig without the block, a system config the user cannot write
    # (another account's Homebrew) and a git that appeared after the install all run no config hook and push with rc 0.
    etcroot=0
    if [ "$TEST" -eq 1 ]; then [ "$ETCGC" != "$UO" ] && etcroot=1; else [ "$(stat -f %u "$ETCGC" 2>/dev/null)" = 0 ] && etcroot=1; fi
    for hk in "hook.ggscan.event pre-push" "hook.ggscan.command $SCAN"; do
        no=$(cd / && to 20 /usr/bin/env -i PATH=/usr/bin:/bin HOME=/nonexistent "$g" config --show-origin --get-all "${hk% *}" </dev/null 2>/dev/null); nrc=$?
        nn=0; nbad=0
        while IFS= read -r nl; do
            [ -n "$nl" ] || continue
            nn=$((nn + 1))
            [ "${nl%%"$TAB"*}" = "file:$ETCGC" ] && [ "$etcroot" -eq 1 ] && [ "${nl#*"$TAB"}" = "${hk#* }" ] || nbad=1
        done <<NOEOF
$no
NOEOF
        { [ "$nrc" -eq 0 ] && [ "$nn" -eq 1 ] && [ "$nbad" -eq 0 ]; } || d "$g: with no forced environment and no home, ${hk% *} does not come exactly once, with the pinned value, from the root-owned $ETCGC (exit $nrc, $nn value(s)): such a git runs no config hook"
    done
    # hook.ggscan.command, each value with its origin (round 8: forced in the environment, so exactly one `command line:` value and no copy in a
    # file the user owns). The value is only compared, never shown.
    ho=$(c config --includes --show-origin --get-all hook.ggscan.command); hn=0; hbad=0; hcl=0
    while IFS= read -r hl; do
        [ -n "$hl" ] || continue
        hn=$((hn + 1)); oc=${hl%%"$TAB"*}; hv=${hl#*"$TAB"}
        [ "$hv" = "$SCAN" ] || hbad=1
        case $oc in
        'command line:') hcl=$((hcl + 1)) ;;
        file:*) of=${oc#file:}
            if [ "$TEST" -eq 1 ]; then [ -n "$UO" ] && [ "$of" = "$UO" ] && uid=501 || uid=0; else uid=$(stat -f %u "$of" 2>/dev/null); fi
            [ "$uid" = 0 ] || d "$g: hook.ggscan.command is set in a user-owned file $(cap "$of") (value not shown): it must be forced in the environment only" ;;
        *) d "$g: hook.ggscan.command is set from a non-file origin ($(cap "${oc%%:*}")) (value not shown)" ;;
        esac
    done <<HOEOF
$ho
HOEOF
    { [ "$hn" -gt 0 ] && [ "$hbad" -eq 0 ]; } || d "$g: hook.ggscan.command differs from $SCAN (value not shown)"
    [ "$hcl" -eq 1 ] || d "$g: hook.ggscan.command comes from the command line (the forced environment) $hcl times, not exactly once"
done

# ---- 5 (round 4): the scan's tools by realpath. /usr/local/bin/ggshield may be a symlink (here into /opt/gitguardian): the realpath of it, of the interpreter
# its first line names, and of python3 must be root-owned. Test mode: only when GGDRIFT_TOOLDIR names the folder (root is not checked there, except
# that GGDRIFT_USEROWNED names a realpath to treat as user-owned, as for the other files).
TOOLDIR=/usr/local/bin; [ "$TEST" -eq 1 ] && TOOLDIR=${GGDRIFT_TOOLDIR:-}
rootowned() { # a realpath: owned by root (test mode: unless it is the one file GGDRIFT_USEROWNED names)
    if [ "$TEST" -eq 1 ]; then [ -z "$UO" ] || [ "$1" != "$UO" ]; else [ "$(stat -f %u "$1" 2>/dev/null)" = 0 ]; fi
}
realtool() { # LABEL PATH : prints the realpath; a finding when it is not a regular root-owned file
    _r=$(to 10 /usr/bin/readlink -f "$2" </dev/null 2>/dev/null)
    case $_r in /*) ;; *) d "the scan's $1 ($(cap "$2")) is missing or cannot be resolved"; return 1 ;; esac
    [ -f "$_r" ] && [ -x "$_r" ] || { d "the scan's $1 ($(cap "$2")) does not resolve to an executable regular file ($(cap "$_r"))"; return 1; }
    rootowned "$_r" || d "the scan's $1 ($(cap "$2")) resolves to $(cap "$_r"), which is not root-owned ($(stat -f %Su:%Sg "$_r"))"
    printf '%s\n' "$_r"
}
if [ -n "$TOOLDIR" ]; then
    ggr=$(realtool ggshield "$TOOLDIR/ggshield")
    if [ -n "$ggr" ] && [ "$(LC_ALL=C head -c 2 "$ggr" 2>/dev/null)" = '#!' ]; then
        ggi=$(LC_ALL=C head -n 1 "$ggr" | sed 's/^#![[:space:]]*//' | awk '{print $1}')
        case $ggi in
        /usr/bin/env | */env) d "the scan's ggshield starts through $(cap "$ggi"), which finds its interpreter on PATH" ;;
        /*) realtool "ggshield's interpreter" "$ggi" >/dev/null ;;
        *) d "the scan's ggshield names an interpreter that is not an absolute path" ;;
        esac
    fi
    realtool python3 "$TOOLDIR/python3" >/dev/null
    # round 6: the scan's fixed PATH puts /usr/local/bin before /usr/bin, so a git, ssh or awk there is what the scan (and what it starts) runs: when present
    # (it need not be), its realpath must be a regular root-owned file too
    for _t in git ssh awk; do
        if [ -e "$TOOLDIR/$_t" ] || [ -L "$TOOLDIR/$_t" ]; then realtool "$_t" "$TOOLDIR/$_t" >/dev/null; fi
    done
fi

# ---- round 25b: the user-owned file of exception lines for NUL-byte files (ggshield-precheck.py reads it; a line `<path> <sha-256>` clears
# one path). It lets a file past the scan, so a change is reported: appears, disappears, changes (sha-256), wrong owner or mode. Only the line
# count and the sha-256 are printed, never the paths in it. The last state seen is STATE/nul-exceptions-seen, rewritten each run (so one change
# is one finding, one alert); wrong owner or mode is a finding on every run.
NX=$GH/.config/ggshield-hooks/nul-exceptions
if [ -L "$NX" ]; then nx_now="bad symlink"; d "$(cap "$NX") is a symbolic link (the scan refuses every push while it is)"
elif [ ! -e "$NX" ]; then nx_now=absent
elif [ ! -f "$NX" ]; then nx_now="bad notfile"; d "$(cap "$NX") is not a regular file (the scan refuses every push while it is)"
else
    nx_now="present $(sha "$NX") $(wc -l < "$NX" | tr -d ' ')"
    [ "$(stat -f %u "$NX" 2>/dev/null)" = "$(id -u)" ] || d "$(cap "$NX") is owned by $(stat -f %Su "$NX" 2>/dev/null), not by $(id -un)"
    case $(stat -f %Sp "$NX" | cut -c6,9) in *w*) d "$(cap "$NX") is group- or other-writable ($(stat -f %Sp "$NX"))" ;; esac
    if ls -lde "$NX" 2>/dev/null | sed 1d | grep -q .; then d "$(cap "$NX") has an ACL entry"; fi
fi
nx_was=$(cat "$STATE/nul-exceptions-seen" 2>/dev/null)
if [ -n "$nx_was" ] || [ "$nx_now" != absent ]; then
    [ -n "$nx_was" ] || nx_was=absent
    if [ "$nx_now" != "$nx_was" ]; then
        case $nx_was:$nx_now in
        absent:present*) d "the NUL-file exceptions file $(cap "$NX") appeared: $(printf %s "$nx_now" | awk '{print $3}') line(s), sha-256 $(printf %s "$nx_now" | awk '{print $2}') (paths not shown)" ;;
        present*:absent) d "the NUL-file exceptions file $(cap "$NX") disappeared (it held $(printf %s "$nx_was" | awk '{print $3}') line(s))" ;;
        present*:present*) d "the NUL-file exceptions file $(cap "$NX") changed: $(printf %s "$nx_was" | awk '{print $3}') -> $(printf %s "$nx_now" | awk '{print $3}') line(s), sha-256 $(printf %s "$nx_was" | awk '{print $2}') -> $(printf %s "$nx_now" | awk '{print $2}') (paths not shown)" ;;
        *) d "the NUL-file exceptions file $(cap "$NX") changed state: $nx_was -> $nx_now" ;;
        esac
    fi
fi
printf '%s\n' "$nx_now" > "$STATE/nul-exceptions-seen" 2>/dev/null

# ---- verdict, marker, alert
post() { # TEXT
    [ -x "$QD" ] || { printf '%s no quarterdeck client at %s\n' "$(now)" "$QD" > "$STATE/alert-failed"; return 1; }
    if to 60 "$QD" --office jeremys-mac post --channel home --not-a-question "$1" </dev/null; then rm -f "$STATE/alert-failed"; return 0; fi
    printf '%s qd post failed\n' "$(now)" > "$STATE/alert-failed"; return 1
}
rm -f "$STATE/died"
if [ -s "$F" ]; then
    sig=$(sha "$F"); [ -n "$sig" ] || sig=$(cksum < "$F")
    { echo "since $(cat "$STATE/drift.since" 2>/dev/null || now)"; echo "checked $(now)"; cat "$F"; } > "$STATE/drift.new" && mv -f "$STATE/drift.new" "$STATE/drift"
    [ -f "$STATE/drift.since" ] || now > "$STATE/drift.since"
    echo "DRIFT: $(wc -l < "$F" | tr -d ' ') finding(s); marker $STATE/drift"; cat "$F"
    if [ "$sig" != "$(cat "$STATE/alerted-sig" 2>/dev/null)" ] || [ -f "$STATE/alert-failed" ]; then
        post "The Mac's machine-wide git hooks no longer match their pin ($(wc -l < "$F" | tr -d ' ') finding(s)). First: $(head -n 1 "$F" | cut -c1-160). All of them: $STATE/drift on the Mac." && printf '%s\n' "$sig" > "$STATE/alerted-sig"
    fi
    exit 1
fi
echo "clean: $ROOT matches the pin"
rm -f "$STATE/drift" "$STATE/drift.since"
# an alert that was never delivered (alert-failed) must still be followed by a post, even though no alerted-sig was written
if [ -f "$STATE/alerted-sig" ]; then post "The Mac's machine-wide git hooks match their pin again." && rm -f "$STATE/alerted-sig"
elif [ -f "$STATE/alert-failed" ]; then post "The Mac's machine-wide git hooks match their pin again; an earlier drift alert or all-clear could not be posted."; fi
now > "$STATE/last-clean"
exit 0
