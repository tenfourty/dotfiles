#!/bin/sh
# test-zshenv-scrubbed.sh -- the scrubbed-launcher row (round 3, 5 Dec 2026). No root, nothing live is written.
#   sh test-zshenv-scrubbed.sh [ZSHENV_FILE]      default: ~/repos/dotfiles/dot_zshenv (the dotfiles source of ~/.zshenv)
# Quarterdeck's launcher drops every environment name that contains KEY, so an office session's shell starts with GIT_CONFIG_COUNT and
# GIT_CONFIG_VALUE_0..4 but no GIT_CONFIG_KEY_*. Sourcing the zshenv there must end with COUNT 5, the five forced keys and values in
# launchd's order, and git working. Each row starts a zsh with `env -i`, an EMPTY ZDOTDIR (so zsh does not read the live ~/.zshenv first)
# and then sources the file under test. The file's forced entries only exist while the root scan script is executable, so the rows
# need /usr/local/libexec/ggshield-git-hooks/ggshield-prepush-scan on this Mac (they say SKIP otherwise, exit 2).
set -u
F=${1:-$HOME/repos/dotfiles/dot_zshenv}
R=/usr/local/libexec/ggshield-git-hooks
[ -x "$R/ggshield-prepush-scan" ] || { echo "SKIP: $R/ggshield-prepush-scan is not executable here, the file forces nothing"; exit 2; }
[ -f "$F" ] || { echo "no file $F" >&2; exit 2; }
F=$(cd "$(dirname "$F")" && pwd -P)/$(basename "$F")   # absolute: the rows run from /
W=$(mktemp -d /tmp/zshenv-scrubbed.XXXXXX) || exit 2
trap 'rm -r -f "$W"' EXIT
mkdir "$W/zd"
ok=0; bad=0
chk() { if [ "$1" = "$2" ]; then ok=$((ok+1)); echo "PASS $3"; else bad=$((bad+1)); echo "FAIL $3 (got [$1], want [$2])"; fi; }
WANT="GIT_CONFIG_COUNT=5
GIT_CONFIG_KEY_0=core.hooksPath
GIT_CONFIG_VALUE_0=$R
GIT_CONFIG_KEY_1=hook.ggscan.command
GIT_CONFIG_VALUE_1=$R/ggshield-prepush-scan
GIT_CONFIG_KEY_2=hook.ggscan.event
GIT_CONFIG_VALUE_2=pre-push
GIT_CONFIG_KEY_3=hook.ggscan.enabled
GIT_CONFIG_VALUE_3=true
GIT_CONFIG_KEY_4=hook.pre-push.enabled
GIT_CONFIG_VALUE_4=true"
WANT=$(printf '%s\n' "$WANT" | LC_ALL=C sort)   # the rows read the environment sorted by name
# zr NAME [VAR=VAL ...]: a zsh with nothing but HOME, ZDOTDIR, PATH and the given variables; sources $F; prints the GIT_CONFIG_* lines (sorted by
# name, which is index order for 0..9), then `git config` answers, then git's exit code. Output in $W/NAME.
zr() {
    n=$1; shift
    (cd / && timeout 30 env -i HOME="$HOME" ZDOTDIR="$W/zd" PATH=/usr/bin:/bin "$@" /bin/zsh -c '
        source "$1"
        /usr/bin/env | /usr/bin/grep "^GIT_CONFIG_" | LC_ALL=C /usr/bin/sort
        echo "--"
        GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 /usr/bin/git config --list --show-scope --name-only | /usr/bin/grep "^command" | /usr/bin/sed "s/^command[[:space:]]*//"
        echo "--"
        GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 /usr/bin/git config --list >/dev/null 2>&1; echo "git-rc=$?"
    ' zsh "$F" </dev/null 2>&1) > "$W/$n"
}
env_part() { sed -n '1,/^--$/p' "$W/$1" | sed '$d'; }
keys_part() { sed -n '/^--$/,$p' "$W/$1" | sed '1d' | sed '/^--$/,$d'; }
rc_part() { grep '^git-rc=' "$W/$1"; }
V0="GIT_CONFIG_VALUE_0=$R GIT_CONFIG_VALUE_1=$R/ggshield-prepush-scan GIT_CONFIG_VALUE_2=pre-push GIT_CONFIG_VALUE_3=true GIT_CONFIG_VALUE_4=true"

# 1. the launcher's environment: COUNT and VALUE_0..4, no KEY_*
zr scrubbed GIT_CONFIG_COUNT=5 $V0
chk "$(env_part scrubbed)" "$WANT" "scrubbed launcher (COUNT 5, VALUE_0..4, no KEY): ends with COUNT 5 and the five keys and values in launchd's order"
chk "$(keys_part scrubbed | tr 'A-Z' 'a-z' | tr '\n' ' ')" "core.hookspath hook.ggscan.command hook.ggscan.event hook.ggscan.enabled hook.pre-push.enabled " "scrubbed launcher: git's command-scope keys are exactly the five"
chk "$(rc_part scrubbed)" "git-rc=0" "scrubbed launcher: git works (git config --list exits 0)"
# 2. a scrubbed KEY_0 alone (the other keys survived): repaired, nothing appended
zr key0 GIT_CONFIG_COUNT=5 GIT_CONFIG_KEY_1=hook.ggscan.command GIT_CONFIG_KEY_2=hook.ggscan.event GIT_CONFIG_KEY_3=hook.ggscan.enabled GIT_CONFIG_KEY_4=hook.pre-push.enabled $V0
chk "$(env_part key0)" "$WANT" "only KEY_0 scrubbed: KEY_0 is repaired to core.hooksPath, COUNT stays 5"
chk "$(rc_part key0)" "git-rc=0" "only KEY_0 scrubbed: git works"
# 3. each other KEY_i scrubbed alone
for i in 1 2 3 4; do
    case $i in 1) k=hook.ggscan.command ;; 2) k=hook.ggscan.event ;; 3) k=hook.ggscan.enabled ;; 4) k=hook.pre-push.enabled ;; esac
    set -- "GIT_CONFIG_KEY_0=core.hooksPath" "GIT_CONFIG_KEY_1=hook.ggscan.command" "GIT_CONFIG_KEY_2=hook.ggscan.event" "GIT_CONFIG_KEY_3=hook.ggscan.enabled" "GIT_CONFIG_KEY_4=hook.pre-push.enabled"
    args=; j=0; for a in "$@"; do [ "$j" = "$i" ] || args="$args $a"; j=$((j+1)); done
    zr "k$i" GIT_CONFIG_COUNT=5 $args $V0
    chk "$(env_part "k$i")" "$WANT" "only KEY_$i scrubbed: repaired, COUNT stays 5"
done
# 4. the environment launchd gives (all keys present): untouched, idempotent
zr launchd GIT_CONFIG_COUNT=5 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_KEY_1=hook.ggscan.command GIT_CONFIG_KEY_2=hook.ggscan.event GIT_CONFIG_KEY_3=hook.ggscan.enabled GIT_CONFIG_KEY_4=hook.pre-push.enabled $V0
chk "$(env_part launchd)" "$WANT" "launchd's full environment: unchanged (COUNT 5, same five)"
# 5. nothing set (a shell outside the GUI session): the file appends the five at 0..4
zr empty
chk "$(env_part empty)" "$WANT" "no GIT_CONFIG_* at all: the five are appended in launchd's order, COUNT 5"
chk "$(rc_part empty)" "git-rc=0" "no GIT_CONFIG_* at all: git works"
# 6. sourced twice: idempotent
(cd / && timeout 30 env -i HOME="$HOME" ZDOTDIR="$W/zd" PATH=/usr/bin:/bin GIT_CONFIG_COUNT=5 $V0 /bin/zsh -c 'source "$1"; source "$1"; /usr/bin/env | /usr/bin/grep "^GIT_CONFIG_" | LC_ALL=C /usr/bin/sort' zsh "$F" </dev/null 2>&1) > "$W/twice"
chk "$(cat "$W/twice")" "$WANT" "scrubbed launcher, file sourced twice: still COUNT 5 and the same five"
# 7. a scrubbed environment whose VALUE_1 is wrong (a different scan command): the file must not leave that as the scan command
zr wrongv GIT_CONFIG_COUNT=5 GIT_CONFIG_VALUE_0=$R GIT_CONFIG_VALUE_1=/bin/true GIT_CONFIG_VALUE_2=pre-push GIT_CONFIG_VALUE_3=true GIT_CONFIG_VALUE_4=true
chk "$(keys_part wrongv | tr 'A-Z' 'a-z' | grep -c '^hook.ggscan.command$')" 1 "a scrubbed VALUE_1 that is not the scan path: the scan path is still forced once (appended)"
chk "$(rc_part wrongv)" "git-rc=0" "a scrubbed VALUE_1 that is not the scan path: git works"
echo "== $ok PASS, $bad FAIL"; [ "$bad" -eq 0 ]
