#!/bin/bash
# test-r35-zshenv.sh -- round 35 part B rows (24 Dec 2026). No sudo, no install, no network; the real git configs are not touched.
#   bash test-r35-zshenv.sh [ZSHENV]      ZSHENV: the zshenv under test (default ../dot_zshenv); round 34's fails the [red-on-old] rows
# With the scanner INSTALLED, a shell that inherits our forced entries and, after them, another entry for one of the same keys used to keep both, and git
# takes the last one: the push went out unscanned. Now every inherited entry for one of our keys that is not exactly ours is made inert.
# S  the scan refuses a push (the stand-in scan always refuses) whatever later entry is inherited: hook.ggscan.enabled, .event, .command, hook.pre-push.enabled
# H  core.hooksPath in a later entry does not move the hooks folder (it holds the commit-time scan)
# I  an include.path in a later entry, whose file sets the same keys, does not outvote ours either (with a scanner, and with none)
# U  only the user folder is there (its own pre-push scans): a later core.hooksPath does not stop it, nor hook.pre-push.enabled=false (git applies that to config hooks only)
# K  what must stay: launchd's five as they are, a parent's other entries, a push the scan passes, no growth over nested shells
# Every row runs once per git found (Apple's and Homebrew's). Apple's ignores hook.<event>.enabled, so its pre-push.enabled rows pass on the old file too.
SRC=$(cd "$(dirname "$0")" && pwd -P)
Z=${1:-$SRC/../dot_zshenv}; Z=$(cd "$(dirname "$Z")" && pwd -P)/$(basename "$Z")
R=/usr/local/libexec/ggshield-git-hooks
W=$(mktemp -d /private/tmp/test-r35z.XXXXXX) || exit 2; trap 'rm -rf "$W"' EXIT
pass=0; fail=0
chk() { if [ "$1" = "$2" ]; then pass=$((pass+1)); echo "PASS $3"; else fail=$((fail+1)); echo "FAIL $3 (got [$1], want [$2])"; fi; }
U="$W/home/Library/Application Support/ggshield/git-hooks"
mkdir -p "$W/zd" "$W/root" "$W/clean" "$W/evil" "$U"
no() { printf '#!/bin/sh\necho "stand-in refused" >&2\nexit 1\n' > "$1"; chmod +x "$1"; }
yes() { printf '#!/bin/sh\nexit 0\n' > "$1"; chmod +x "$1"; }
no "$W/root/ggshield-prepush-scan"; no "$W/root/pre-commit"; yes "$W/clean/ggshield-prepush-scan"; no "$U/pre-push"
grep -q "$R" "$Z" || { echo "$Z does not name $R" >&2; exit 2; }
sed "s|$R|$W/root|g" "$Z" > "$W/with"; sed "s|$R|$W/clean|g" "$Z" > "$W/passing"; sed "s|$R|$W/absent|g" "$Z" > "$W/user"
sed -e "s|$R|$W/absent|g" -e 's|Application Support/ggshield/git-hooks|absent|' "$Z" > "$W/none"
printf '[hook "ggscan"]\n\tenabled = false\n\tevent =\n[hook "noscanner"]\n\tenabled = false\n[core]\n\thooksPath = %s\n' "$W/evil" > "$W/inc"
unset "${!GIT_@}"
env -i PATH=/usr/bin:/bin git init -q --bare "$W/remote.git" 2>/dev/null; env -i PATH=/usr/bin:/bin git init -q "$W/repo" 2>/dev/null
landed() { if env -i PATH=/usr/bin:/bin git --git-dir="$W/remote.git" rev-parse -q --verify refs/heads/x >/dev/null; then echo landed; env -i PATH=/usr/bin:/bin git --git-dir="$W/remote.git" update-ref -d refs/heads/x; else echo nothing; fi; }   # and clears it for the next row
# z FILES CMD [VAR=VAL...]: a clean zsh that sources each of FILES in turn, then runs CMD
z() { local f=$1 c=$2; shift 2; (cd "$W/repo" && $H "$@" /bin/zsh -c 'for f in ${=1}; do source "$f" 2>/dev/null; done; eval "$2"' zsh "$f" "$c" </dev/null 2>&1); }
PUSH="git push -q $W/remote.git HEAD:refs/heads/x"
# five ROOT: launchd's five entries for the hooks folder ROOT; six ROOT KEY VALUE: the same with one later entry
E=()
five() { E=(GIT_CONFIG_COUNT=5 GIT_CONFIG_KEY_0=core.hooksPath "GIT_CONFIG_VALUE_0=$1" GIT_CONFIG_KEY_1=hook.ggscan.command "GIT_CONFIG_VALUE_1=$1/ggshield-prepush-scan" GIT_CONFIG_KEY_2=hook.ggscan.event GIT_CONFIG_VALUE_2=pre-push
    GIT_CONFIG_KEY_3=hook.ggscan.enabled GIT_CONFIG_VALUE_3=true GIT_CONFIG_KEY_4=hook.pre-push.enabled GIT_CONFIG_VALUE_4=true); }
six() { five "$1"; E[0]=GIT_CONFIG_COUNT=6; E+=("GIT_CONFIG_KEY_5=$2" "GIT_CONFIG_VALUE_5=$3"); }
LIST='/usr/bin/env | /usr/bin/grep "^GIT_CONFIG_" | LC_ALL=C /usr/bin/sort'
for g in /usr/bin /opt/homebrew/bin; do
    [ -x "$g/git" ] || continue; v="git $("$g/git" --version | cut -d' ' -f3)"
    H="env -i HOME=$W/home ZDOTDIR=$W/zd PATH=$g:/usr/bin:/bin GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1"
    old=red-on-old; [ "$g" = /opt/homebrew/bin ] || old="green on old: this git has no such switch"
    $H git -C "$W/repo" -c user.name=t -c user.email=t@invalid commit -q --allow-empty -m x
    five "$W/root"; z "$W/with" "$PUSH" "${E[@]}" >/dev/null; chk "$(landed)" nothing "S0 our five inherited and nothing else: refused ($v)"
    for kv in "hook.ggscan.enabled=false" "HOOK.ggscan.Enabled=false" "hook.ggscan.enabled=no" "hook.ggscan.event=" "Hook.ggscan.EVENT=" "hook.ggscan.command=/usr/bin/true" "hOOK.ggscan.commanD=/usr/bin/true"; do
        six "$W/root" "${kv%%=*}" "${kv#*=}"; z "$W/with" "$PUSH" "${E[@]}" >/dev/null; chk "$(landed)" nothing "S1 [red-on-old] $kv after our five: refused ($v)"
        z "$W/with $W/with" "$PUSH" "${E[@]}" >/dev/null; chk "$(landed)" nothing "S1n [red-on-old] ... and in a nested shell ($v)"
    done
    for kv in "hook.pre-push.enabled=false" "Hook.pre-push.ENABLED=0"; do
        six "$W/root" "${kv%%=*}" "${kv#*=}"; z "$W/with" "$PUSH" "${E[@]}" >/dev/null; chk "$(landed)" nothing "S2 [$old] $kv after our five: refused ($v)"
    done
    z "$W/with" "$PUSH" GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=hook.ggscan.enabled GIT_CONFIG_VALUE_0=true GIT_CONFIG_KEY_1=hook.ggscan.enabled GIT_CONFIG_VALUE_1=false >/dev/null
    chk "$(landed)" nothing "S3 [red-on-old] only one of ours inherited, with enabled=false after it: refused ($v)"
    # git reads COUNT=002 as 2; the entry at index 2 is outside the list until the block appends there and raises COUNT
    z "$W/with" "$PUSH" GIT_CONFIG_COUNT=002 GIT_CONFIG_KEY_0=user.name GIT_CONFIG_VALUE_0=zz GIT_CONFIG_KEY_1=user.name GIT_CONFIG_VALUE_1=zz GIT_CONFIG_KEY_6=hook.ggscan.enabled GIT_CONFIG_VALUE_6=false GIT_CONFIG_KEY_2=user.name GIT_CONFIG_VALUE_2=zz >/dev/null
    chk "$(landed)" nothing "S4 a COUNT with leading zeros and an entry waiting beyond it: refused ($v)"
    chk "$(z "$W/with" 'git config --get-all hook.ggscan.command; echo $GIT_CONFIG_COUNT' GIT_CONFIG_COUNT=002 GIT_CONFIG_KEY_0=user.name GIT_CONFIG_VALUE_0=zz GIT_CONFIG_KEY_1=user.name GIT_CONFIG_VALUE_1=zz | tr '\n' ' ')" "$W/root/ggshield-prepush-scan 5 " "S5 [red-on-old] ... and git still works there: our five replace that list ($v)"
    for k in core.hooksPath core.hookspath CORE.HOOKSPATH; do
        six "$W/root" $k "$W/evil"; chk "$(z "$W/with" 'git config --get core.hooksPath' "${E[@]}")" "$W/root" "H1 [red-on-old] $k=<another folder> after our five: git's hooks folder is still ours ($v)"
        n=$($H git -C "$W/repo" rev-list --count HEAD); z "$W/with" 'git -c user.name=t -c user.email=t@invalid commit -q --allow-empty -m y' "${E[@]}" >/dev/null
        chk "$($H git -C "$W/repo" rev-list --count HEAD)" "$n" "H2 [red-on-old] ... and the folder's pre-commit still refuses a commit ($v)"
    done
    for k in include.path Include.PATH "includeIf.gitdir:/.path"; do
        six "$W/root" "$k" "$W/inc"; z "$W/with" "$PUSH" "${E[@]}" >/dev/null; chk "$(landed)" nothing "I1 [red-on-old] $k=<a file with enabled=false and an empty event> after our five: refused ($v)"
        chk "$(z "$W/with" 'git config --get core.hooksPath' "${E[@]}")" "$W/root" "I2 [red-on-old] ... and the hooks folder is still ours ($v)"
        chk "$(z "$W/with $W/with $W/with" 'echo $GIT_CONFIG_COUNT' "${E[@]}")" "$(z "$W/with" 'echo $GIT_CONFIG_COUNT' "${E[@]}")" "I3 ... and nested shells add nothing more ($v)"
        z "$W/none" 'exec zsh -c "source \$1; eval \$2" zsh '"$W/none"' "'"export GIT_CONFIG_KEY_\$GIT_CONFIG_COUNT='$k' GIT_CONFIG_VALUE_\$GIT_CONFIG_COUNT=$W/inc GIT_CONFIG_COUNT=\$((GIT_CONFIG_COUNT+1)); source $W/none 2>/dev/null; $PUSH"'"' >/dev/null
        chk "$(landed)" nothing "I4 [red-on-old] no scanner at all, $k after the refusing entries: refused ($v)"
    done
    for kv in "hook.pre-push.enabled=false" "core.hooksPath=$W/evil"; do
        t=red-on-old; case $kv in hook.*) t=green-both ;; esac
        z "$W/user" "$PUSH" GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=core.hooksPath "GIT_CONFIG_VALUE_0=$U" "GIT_CONFIG_KEY_1=${kv%%=*}" "GIT_CONFIG_VALUE_1=${kv#*=}" >/dev/null
        chk "$(landed)" nothing "U1 [$t] only the user folder, ${kv%%=*} after our entry: its pre-push still refuses ($v)"
    done
    five "$W/root"; chk "$(z "$W/with" "$LIST" "${E[@]}" | grep -v -e _GLOBAL -e _NOSYSTEM)" "$(printf '%s\n' "${E[@]}" | LC_ALL=C sort)" "K1 launchd's five are left exactly as they are ($v)"
    chk "$(z "$W/with" 'git config user.name; git config hook.other.command; git config hook.ggscan.command' GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=user.name GIT_CONFIG_VALUE_0=zz GIT_CONFIG_KEY_1=hook.other.command GIT_CONFIG_VALUE_1=/bin/x | tr '\n' ' ')" \
        "zz /bin/x $W/root/ggshield-prepush-scan " "K2 a parent's own entries, another config hook included, are kept ($v)"
    six "$W/clean" hook.ggscan.enabled false; chk "$(z "$W/passing" "$PUSH" "${E[@]}")$(landed)" landed "K3 a push the scan passes still lands, with nothing printed ($v)"
    six "$W/root" hook.ggscan.event ""; chk "$(z "$W/with $W/with $W/with" 'echo $GIT_CONFIG_COUNT' "${E[@]}")" 6 "K4 three nested shells: the list does not grow ($v)"
done
echo "== $pass PASS, $fail FAIL"; [ "$fail" -eq 0 ]
