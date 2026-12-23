#!/bin/bash
# test-r34.sh -- round 34 rows (23 Dec 2026). No sudo, no install, no network; the real git configs are not touched.
#   bash test-r34.sh [ZSHENV]      ZSHENV: the zshenv under test (default ../dot_zshenv); an older one fails the [red-on-old] rows
# N  (runcove-0cn27.256.4) hook.noscanner entries inherited by a nested shell: with a scanner they are made inert (N1, N2) [red-on-old]; with none, our refusing
#    entries are kept once however deep the shells nest (N3) [red-on-old] and a push is refused (N4); a half set or a switched-off one still ends refused
#    (N5, N6), and so do a command that only looks like ours (N8), a key in another letter case (N9) and an enabled=false in a config file (N10) [red-on-old].
# J  (runcove-0cn27.256.9) the judge names a range by its tip and a count, never the ^<sha> list (J1), and a plain base..head as it was given (J2).
# The alias row is in drift/test-drift.sh and the commit-time wording row is C2W in test-r33.sh.
SRC=$(cd "$(dirname "$0")" && pwd -P)
Z=${1:-$SRC/../dot_zshenv}; Z=$(cd "$(dirname "$Z")" && pwd -P)/$(basename "$Z")
R=/usr/local/libexec/ggshield-git-hooks
W=$(mktemp -d /private/tmp/test-r34.XXXXXX) || exit 2; trap 'rm -rf "$W"' EXIT
pass=0; fail=0
chk() { if [ "$1" = "$2" ]; then pass=$((pass+1)); echo "PASS $3"; else fail=$((fail+1)); echo "FAIL $3 (got [$1], want [$2])"; fi; }
mkdir -p "$W/zd" "$W/home" "$W/root"; printf '#!/bin/sh\nexit 0\n' > "$W/root/ggshield-prepush-scan"; chmod +x "$W/root/ggshield-prepush-scan"
sed "s|$R|$W/root|g" "$Z" > "$W/with"; sed "s|$R|$W/none|g" "$Z" > "$W/without"
git init -q --bare "$W/remote.git" 2>/dev/null; git init -q "$W/repo" 2>/dev/null
H="env -i HOME=$W/home ZDOTDIR=$W/zd PATH=/usr/bin:/bin GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1"
$H git -C "$W/repo" -c user.name=t -c user.email=t@invalid commit -q --allow-empty -m x
# z FILES CMD [VAR=VAL...]: a clean zsh that sources each of FILES in turn, then runs CMD
z() { local f=$1 c=$2; shift 2; (cd "$W/repo" && $H "$@" /bin/zsh -c 'for f in ${=1}; do source "$f" 2>/dev/null; done; eval "$2"' zsh "$f" "$c" </dev/null 2>&1); }
LIVE='git config --list --show-scope --name-only | grep -c "^command.*hook\.noscanner\."'
PUSH="git push -q $W/remote.git HEAD:refs/heads/x"
landed() { if git --git-dir="$W/remote.git" rev-parse -q --verify refs/heads/x >/dev/null; then echo landed; git --git-dir="$W/remote.git" update-ref -d refs/heads/x; else echo nothing; fi; }   # and clears it for the next row
NOCMD="sh -c 'echo no >&2; exit 1' noscanner"
chk "$(z "$W/without $W/with" "$LIVE")" 0 "N1 [red-on-old] a nested shell that finds a scanner drops the inherited hook.noscanner pair"
chk "$(z "$W/without $W/with" 'git config --list >/dev/null; echo $?; git config --get-all hook.ggscan.command | tail -1' | tr '\n' ' ')" "0 $W/root/ggshield-prepush-scan " "N2 ... and git works, with the scan command forced"
chk "$(z "$W/without $W/without $W/without" "$LIVE")" 3 "N3 [red-on-old] three nested shells with no scanner hold one set of hook.noscanner entries (event, command, enabled)"
z "$W/without $W/without" "$PUSH" >/dev/null; chk "$(landed)" nothing "N4 ... and a push is refused"
for v in "event pre-push" "command $NOCMD" "enabled false"; do
    z "$W/without" "$PUSH" GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0="hook.noscanner.${v%% *}" GIT_CONFIG_VALUE_0="${v#* }" >/dev/null
    chk "$(landed)" nothing "N5 with no scanner and only hook.noscanner.${v%% *} inherited, a push is refused"
done
z "$W/without" "$PUSH" GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=hook.noscanner.event GIT_CONFIG_VALUE_0=pre-push GIT_CONFIG_KEY_1=hook.noscanner.command GIT_CONFIG_VALUE_1=/usr/bin/true >/dev/null
chk "$(landed)" nothing "N6 an inherited pair whose command passes everything does not stand in for ours"
for g in /usr/bin /opt/homebrew/bin; do
    [ -x "$g/git" ] || continue; v="$g $("$g/git" --version | cut -d' ' -f3)"; P="PATH=$g:/usr/bin:/bin"
    z "$W/without" "$PUSH" "$P" GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=hook.noscanner.event GIT_CONFIG_VALUE_0=pre-push GIT_CONFIG_KEY_1=hook.noscanner.command GIT_CONFIG_VALUE_1="sh -c 'exit 0; exit 1' noscanner" >/dev/null
    chk "$(landed)" nothing "N8 [red-on-old] an inherited command with only our beginning and end does not stand in for ours ($v)"
    for k in Hook.noscanner.enabled HOOK.noscanner.ENABLED hook.pre-push.enabled Hook.pre-push.Enabled; do
        z "$W/without" "$PUSH" "$P" GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=$k GIT_CONFIG_VALUE_0=false >/dev/null
        chk "$(landed)" nothing "N9 [red-on-old] $k=false inherited does not switch the refusal off ($v)"
    done
    for k in noscanner pre-push; do
        printf '[hook "%s"]\n\tenabled = false\n' "$k" > "$W/gc"
        z "$W/without" "$PUSH" "$P" GIT_CONFIG_GLOBAL="$W/gc" >/dev/null
        chk "$(landed)" nothing "N10 [red-on-old] hook.$k.enabled=false in a config file does not switch the refusal off ($v)"
    done
done
$H git -C "$W/repo" push -q "$W/remote.git" HEAD:refs/heads/x 2>/dev/null; chk "$(landed)" landed "N7 control: the same push with none of our entries lands"
J="import importlib.util as u,sys; s=u.spec_from_file_location('j',sys.argv[1]); m=u.module_from_spec(s); s.loader.exec_module(m); print(m.range_text(sys.argv[2].split()))"
chk "$(python3 -I -B -c "$J" "$SRC/files/ggshield-judge.py" "aaa ^bbb ^ccc" 2>&1 | tail -1)" "aaa (2 remote commit(s) excluded)" "J1 a range that leaves out remote commits is named by its tip and a count"
chk "$(python3 -I -B -c "$J" "$SRC/files/ggshield-judge.py" "aaa..bbb" 2>&1 | tail -1)" "aaa..bbb" "J2 a plain range is named as given"
chk "$(sed -n '/^def judge(/,/^# ggshield 1/p' "$SRC/files/ggshield-judge.py" | grep -c '{rng}')" 0 "J3 no message of judge() prints the raw range"
echo "== $pass PASS, $fail FAIL"; [ "$fail" -eq 0 ]
