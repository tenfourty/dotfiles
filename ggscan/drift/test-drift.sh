#!/bin/sh
# test-drift.sh -- no root, no launchd, no network: the drift check against scratch copies (--test) under ${DRIFT_T:-$TMPDIR/ggscan-drift-t}.
#   sh test-drift.sh                      against ./ggshield-hooks-drift.sh
#   DRIFT_SCRIPT=/path/old.sh sh test-drift.sh   against another copy (used to show which rows fail before a fix)
# The harness gives a script BOTH the old interface (GGDRIFT_TEST=1 and GGDRIFT_LAUNCHD_*) and the current one (--test, GGDRIFT_L_*), so an
# older copy can be run for the fail-before list; the current script must ignore the environment form.
HERE=$(cd "$(dirname "$0")" && pwd -P); SRC=$HERE/..
SCRIPT=${DRIFT_SCRIPT:-$SRC/files/ggshield-hooks-drift.sh}   # round 3: the script lives in files/ (root-owned beside the hooks after install)
# Safety: a script that ignores --test would run for real (and post to Slack). Only a script that knows the flag, or one explicitly
# marked as the old environment-mode interface (DRIFT_ENVMODE=1: the harness then sets GGDRIFT_TEST=1 and every path), may be tested.
if [ -n "${DRIFT_SCRIPT:-}" ] && ! grep -q -- '--test' "$SCRIPT" && [ "${DRIFT_ENVMODE:-}" != 1 ]; then echo "refusing: $SCRIPT does not know --test (set DRIFT_ENVMODE=1 for the old interface)"; exit 2; fi
T=${DRIFT_T:-${TMPDIR:-/tmp}/ggscan-drift-t}; ok=0; bad=0
chk() { if [ "$1" = "$2" ]; then ok=$((ok+1)); echo "PASS $3"; else bad=$((bad+1)); echo "FAIL $3 (got $1, want $2)"; fi; }
fresh() { # $T/root (a copy of the pin), $T/home, $T/state, a qd stub that logs its arguments, a second git with its own system config
    chmod -RN "$T" 2>/dev/null
    rm -rf "$T"; mkdir -p "$T/home" "$T/state" "$T/bin" "$T/root" || exit 2
    chmod 755 "$T/root"
    while read -r kind a b c; do
        case $kind in
        f) cp "$SRC/files/$c" "$T/root/$c"; if [ "$b" = x ]; then chmod 755 "$T/root/$c"; else chmod 644 "$T/root/$c"; fi ;;
        l) ln -s "$a" "$T/root/$b" ;;
        esac
    done < "$HERE/pinned-manifest"
    zshenv core.hooksPath "$T/root"
    # round 8 (5 Dec 2026): the agent's command sets the pairs; no config file holds hook.ggscan.command (only the event). Round 9 (same day, security's blocker): five pairs
    printf '<string>/bin/launchctl setenv GIT_CONFIG_COUNT 5; /bin/launchctl setenv GIT_CONFIG_KEY_0 core.hooksPath; /bin/launchctl setenv GIT_CONFIG_VALUE_0 "%s"; /bin/launchctl setenv GIT_CONFIG_KEY_1 hook.ggscan.command; /bin/launchctl setenv GIT_CONFIG_VALUE_1 "%s/ggshield-prepush-scan"; /bin/launchctl setenv GIT_CONFIG_KEY_2 hook.ggscan.event; /bin/launchctl setenv GIT_CONFIG_VALUE_2 pre-push; /bin/launchctl setenv GIT_CONFIG_KEY_3 hook.ggscan.enabled; /bin/launchctl setenv GIT_CONFIG_VALUE_3 true; /bin/launchctl setenv GIT_CONFIG_KEY_4 hook.pre-push.enabled; /bin/launchctl setenv GIT_CONFIG_VALUE_4 true</string>\n' "$T/root" "$T/root" > "$T/home/hookspath.plist"
    printf '[core]\n\thooksPath = %s\n[hook "ggscan"]\n\tevent = pre-push\n' "$T/root" > "$T/home/.gitconfig"
    printf '#!/bin/sh\necho "$@" >> "%s/posts"\n[ -f "%s/qdfail" ] && exit 1\nexit 0\n' "$T" "$T" > "$T/bin/qd"; chmod 755 "$T/bin/qd"
    printf '#!/bin/sh\nGIT_CONFIG_SYSTEM="%s/sys2" exec /usr/bin/git "$@"\n' "$T" > "$T/bin/git2"; chmod 755 "$T/bin/git2"; : > "$T/sys2"
    # round 30: each git's system config includes the root-owned /etc/gitconfig stand-in, which holds the event and the command (as install.sh and apply-user.sh leave it); a git without that is a finding
    printf '[hook "ggscan"]\n\tevent = pre-push\n\tcommand = %s/ggshield-prepush-scan\n' "$T/root" > "$T/etc-gitconfig"; printf '[include]\n\tpath = %s/etc-gitconfig\n' "$T" > "$T/sys2"
    # a git that ignores this Mac's real /etc/gitconfig (the installed hook sets hook.ggscan.command there since 3 Dec)
    printf '#!/bin/sh\nGIT_CONFIG_SYSTEM="%s/sys1" exec /usr/bin/git "$@"\n' "$T" > "$T/bin/git1"; chmod 755 "$T/bin/git1"; : > "$T/sys1"; printf '[include]\n\tpath = %s/etc-gitconfig\n' "$T" > "$T/sys1"
    : > "$T/posts"
    LSHELL= LCOUNT=5 L_KEY0=core.hooksPath L_VAL0=$T/root L_KEY1=hook.ggscan.command L_VAL1=$T/root/ggshield-prepush-scan L_KEY2=hook.ggscan.event L_VAL2=pre-push L_KEY3=hook.ggscan.enabled L_VAL3=true L_KEY4=hook.pre-push.enabled L_VAL4=true TOUT= TZ1= TZ2= UOWN= LPARAMS= LGLOBAL= LXDG= LHOME= MAN= TOOLD= LDEV= LGEP= LGSC= LHP= LSCF= LPNU= LXN=
}
zshenv() { # KEY VALUE [EXTRA LINE]: the scratch ~/.zshenv, with the same forced pairs as the real one (round 9: COUNT 5, KEY_1 the scan command, KEY_2..4 event, enabled, hook.pre-push.enabled) and the old-style _ggh line
    printf '_ggh="%s"\nexport GIT_CONFIG_COUNT=5 GIT_CONFIG_KEY_0=%s GIT_CONFIG_VALUE_0=%s GIT_CONFIG_KEY_1=hook.ggscan.command GIT_CONFIG_VALUE_1=%s/ggshield-prepush-scan GIT_CONFIG_KEY_2=hook.ggscan.event GIT_CONFIG_VALUE_2=pre-push GIT_CONFIG_KEY_3=hook.ggscan.enabled GIT_CONFIG_VALUE_3=true GIT_CONFIG_KEY_4=hook.pre-push.enabled GIT_CONFIG_VALUE_4=true\n' "$T/root" "$1" "$2" "$T/root" > "$T/home/.zshenv"
    [ -z "${3:-}" ] || printf '%s\n' "$3" >> "$T/home/.zshenv"
}
run() { # prints the exit code; output in $T/out
    (cd / && { [ -z "$LXN" ] || export "GGDRIFT_L_$LXN=1"; } && GGDRIFT_TEST=1 GGDRIFT_ROOT="$T/root" GGDRIFT_STATE="$T/state" GGDRIFT_QD="$T/bin/qd" GGDRIFT_ZSHENV="$T/home/.zshenv" \
      GGDRIFT_PLIST="$T/home/hookspath.plist" GGDRIFT_HOME="$T/home" GGDRIFT_GITS="$T/bin/git1 $T/bin/git2" GGDRIFT_TIMEOUT="${TOUT:-/usr/bin/timeout}" GGDRIFT_SHELL="${LSHELL:-/bin/zsh}" \
      GGDRIFT_LAUNCHD_COUNT=$LCOUNT GGDRIFT_LAUNCHD_KEY=$L_KEY0 GGDRIFT_LAUNCHD_VALUE=$L_VAL0 \
      GGDRIFT_L_GIT_CONFIG_COUNT=$LCOUNT GGDRIFT_L_GIT_CONFIG_KEY_0=$L_KEY0 GGDRIFT_L_GIT_CONFIG_VALUE_0=$L_VAL0 \
      GGDRIFT_L_GIT_CONFIG_KEY_1=$L_KEY1 GGDRIFT_L_GIT_CONFIG_VALUE_1=$L_VAL1 \
      GGDRIFT_L_GIT_CONFIG_KEY_2=$L_KEY2 GGDRIFT_L_GIT_CONFIG_VALUE_2=$L_VAL2 GGDRIFT_L_GIT_CONFIG_KEY_3=$L_KEY3 GGDRIFT_L_GIT_CONFIG_VALUE_3=$L_VAL3 \
      GGDRIFT_L_GIT_CONFIG_KEY_4=$L_KEY4 GGDRIFT_L_GIT_CONFIG_VALUE_4=$L_VAL4 \
      GGDRIFT_L_GIT_CONFIG_PARAMETERS="$LPARAMS" GGDRIFT_L_GIT_CONFIG_GLOBAL="$LGLOBAL" GGDRIFT_L_XDG_CONFIG_HOME="$LXDG" GGDRIFT_L_HOME="$LHOME" GGDRIFT_TOOLDIR="$TOOLD" GGDRIFT_L_DEVELOPER_DIR="$LDEV" GGDRIFT_L_GIT_EXEC_PATH="$LGEP" GGDRIFT_L_GIT_SSH_COMMAND="$LGSC" GGDRIFT_L_https_proxy="$LHP" GGDRIFT_L_SSL_CERT_FILE="$LSCF" GGDRIFT_L_PYTHONNOUSERSITE="$LPNU" GGDRIFT_MANIFEST="${MAN:-$HERE/pinned-manifest}" GGDRIFT_ZB1="$TZ1" GGDRIFT_ZB2="$TZ2" GGDRIFT_USEROWNED="$UOWN" GGDRIFT_ETCGC="$T/etc-gitconfig" \
      /usr/bin/timeout 120 sh "$SCRIPT" --test </dev/null > "$T/out" 2>&1; echo $?)
}
posts() { wc -l < "$T/posts" | tr -d ' '; }
alarm() { # NAME, setup command, expected text in the findings
    fresh; eval "$2"; rc=$(run)
    chk "$rc" 1 "$1: rc 1"
    grep -q '^DRIFT' "$T/out"; chk $? 0 "$1: says DRIFT"
    grep -q "$3" "$T/out"; chk $? 0 "$1: finding names it ($3)"
    [ -f "$T/state/drift" ]; chk $? 0 "$1: marker written"
    chk "$(posts)" 1 "$1: one alert"
}
[ -s "$HERE/pinned-manifest" ] || { echo "no pinned-manifest: run make-pin.sh"; exit 2; }
fresh; rc=$(run); chk "$rc" 0 "clean: rc 0"; chk "$(posts)" 0 "clean: no alert"
[ ! -f "$T/state/drift" ]; chk $? 0 "clean: no marker"
# ---- round 32 (12 Dec 2026, runcove-0cn27.256.7, security's ruling of 9 Dec): GIT_SSL_CAINFO from GitGuardian's `vault init` is allowed in a zsh probe
# only for the vault's own file and with the same shell's HTTPS_PROXY on loopback as user gitguardian. The password below is made up; no output may hold it.
PW=Zq7-made-up-pw; GOODPX="http://gitguardian:$PW@127.0.0.1:45142"
ASD='$T/home/Library/Application Support/com.gitguardian.desktop'; CCP='$T/home/.cache/gitguardian-shell-ca.pem'
cainit() { # makes the vault bundle and its copy in the scratch home, then appends the given export lines to the scratch ~/.zshenv
    mkdir -p "$T/home/Library/Application Support/com.gitguardian.desktop" "$T/home/.cache" "$T/other"
    echo cert > "$T/home/Library/Application Support/com.gitguardian.desktop/shell-ca-abc.pem"; echo cert > "$T/home/.cache/gitguardian-shell-ca.pem"; echo cert > "$T/other/ca.pem"
}
ex() { _r=$(eval "printf %s \"$1\""); eval "printf %s \"$_r\""; } # a path with $T / $TP in it, expanded now (twice: ASD and CCP hold their own $T)
caenv() { printf 'export GIT_SSL_CAINFO="%s"\n' "$1" >> "$T/home/.zshenv"; [ -z "${2:-}" ] || printf 'export HTTPS_PROXY="%s"\n' "$2" >> "$T/home/.zshenv"; [ -z "${3:-}" ] || printf '%s\n' "$3" >> "$T/home/.zshenv"; }
caok() { fresh; cainit; eval "$3"; caenv "$(ex "$1")" "$2" "${4:-}"; rc=$(run); chk "$rc" 0 "round 32 allowed: $5"; chk "$(posts)" 0 "round 32 allowed: $5: no alert"; }
cabad() { # NAME PATH PROXY SETUP WANT-TEXT [EXTRA LINE]
    fresh; cainit; eval "$4"; caenv "$(ex "$2")" "$3" "${6:-}"; rc=$(run)
    chk "$rc" 1 "round 32 refused: $1: rc 1"; grep -q "GIT_SSL_CAINFO and it is not allowed: $5" "$T/out"; chk $? 0 "round 32 refused: $1: says why ($5)"
    [ "$(grep -c 'GIT_SSL_CAINFO' "$T/out")" -ge 1 ]; chk $? 0 "round 32 refused: $1: names GIT_SSL_CAINFO"
    grep -rq "$PW" "$T/out" "$T/posts" "$T/state" 2>/dev/null; chk $? 1 "round 32 refused: $1: no output holds the proxy password"
}
caok '$ASD/shell-ca-abc.pem' "$GOODPX" : "" "the vault bundle with the vault's proxy (password not printed)"
grep -rq "$PW" "$T/out" "$T/posts" "$T/state" 2>/dev/null; chk $? 1 "round 32 allowed: no output holds the proxy password"
caok '$CCP' "$GOODPX" : "" "the vault's copy"
caok '$ASD/shell-ca-abc.pem' "http://gitguardian@127.0.0.1:45142" : "" "a proxy with no password"
caok '$ASD/shell-ca-abc.pem' "http://gitguardian:$PW@[::1]:45142" : "" "an IPv6 loopback proxy"
caok '$ASD/shell-ca-abc.pem' "$GOODPX" : 'export https_proxy="$HTTPS_PROXY"' "lower-case https_proxy equal to HTTPS_PROXY"
caok '$ASD/link-in.pem' "$GOODPX" 'ln -s shell-ca-abc.pem "$T/home/Library/Application Support/com.gitguardian.desktop/link-in.pem"' "" "a symlink that stays in the folder"
cabad "another path" '$T/other/ca.pem' "$GOODPX" : 'the path is neither in the GitGuardian app support folder nor the vault'
cabad "symlink out of the bundle folder" '$ASD/link-out.pem' "$GOODPX" 'ln -s "$T/other/ca.pem" "$T/home/Library/Application Support/com.gitguardian.desktop/link-out.pem"' 'the real path leaves the folder'
cabad "symlink out of the copy" '$CCP' "$GOODPX" 'rm "$T/home/.cache/gitguardian-shell-ca.pem"; ln -s "$T/other/ca.pem" "$T/home/.cache/gitguardian-shell-ca.pem"' 'the real path leaves the folder'
cabad "dot-dot" '$ASD/../../../other/ca.pem' "$GOODPX" : "the path has a '.', '..' or empty part"
cabad "dot-dot back into the folder" '$ASD/../com.gitguardian.desktop/shell-ca-abc.pem' "$GOODPX" : "the path has a '.', '..' or empty part"
cabad "the copy is a symlink to another file in the same folder" '$CCP' "$GOODPX" 'echo c > "$T/home/.cache/other.pem"; rm "$T/home/.cache/gitguardian-shell-ca.pem"; ln -s other.pem "$T/home/.cache/gitguardian-shell-ca.pem"' 'the real path is not exactly the vault'
cabad "a directory" '$ASD/sub' "$GOODPX" 'mkdir "$T/home/Library/Application Support/com.gitguardian.desktop/sub"' 'the real path is not a regular file'
cabad "a file in a subfolder" '$ASD/sub/x.pem' "$GOODPX" 'mkdir "$T/home/Library/Application Support/com.gitguardian.desktop/sub"; echo c > "$T/home/Library/Application Support/com.gitguardian.desktop/sub/x.pem"' 'the real path leaves the folder'
cabad "a missing file" '$ASD/none.pem' "$GOODPX" : 'the file does not exist'
cabad "the bundle folder is itself a symlink" '$ASD/shell-ca-abc.pem' "$GOODPX" 'mv "$T/home/Library/Application Support/com.gitguardian.desktop" "$T/elsewhere"; ln -s "$T/elsewhere" "$T/home/Library/Application Support/com.gitguardian.desktop"' 'a folder on the way is a symlink or missing'
cabad "the cache folder is itself a symlink" '$CCP' "$GOODPX" 'mv "$T/home/.cache" "$T/elsewhere"; ln -s "$T/elsewhere" "$T/home/.cache"' 'a folder on the way is a symlink or missing'
cabad "non-loopback proxy" '$ASD/shell-ca-abc.pem' "http://gitguardian:$PW@10.0.0.5:45142" : 'HTTPS_PROXY is not http://gitguardian'
cabad "wrong proxy user" '$ASD/shell-ca-abc.pem' "http://someone:$PW@127.0.0.1:45142" : 'HTTPS_PROXY is not http://gitguardian'
cabad "no proxy" '$ASD/shell-ca-abc.pem' "" : 'the same shell has no HTTPS_PROXY'
cabad "no port" '$ASD/shell-ca-abc.pem' "http://gitguardian:$PW@127.0.0.1" : 'HTTPS_PROXY is not http://gitguardian'
cabad "two @ (the real host is not loopback)" '$ASD/shell-ca-abc.pem' "http://gitguardian@evil@127.0.0.1:45142" : 'HTTPS_PROXY is not http://gitguardian'
cabad "loopback as the user part" '$ASD/shell-ca-abc.pem' "http://127.0.0.1@evil:$PW" : 'HTTPS_PROXY is not http://gitguardian'
cabad "a longer user name" '$ASD/shell-ca-abc.pem' "http://gitguardianx:$PW@127.0.0.1:45142" : 'HTTPS_PROXY is not http://gitguardian'
cabad "https scheme" '$ASD/shell-ca-abc.pem' "https://gitguardian:$PW@127.0.0.1:45142" : 'HTTPS_PROXY is not http://gitguardian'
cabad "lower-case https_proxy disagrees (another host)" '$ASD/shell-ca-abc.pem' "$GOODPX" : 'https_proxy (lower case) is set and differs' "export https_proxy=\"http://gitguardian:$PW@10.0.0.5:1\""
cabad "only lower-case https_proxy is set" '$ASD/shell-ca-abc.pem' "" : 'the same shell has no HTTPS_PROXY' "export https_proxy=\"$GOODPX\""
cabad "class of an other path is named" '$T/other/ca.pem' "$GOODPX" : '.*it names a file of class: other'
cabad "class of a refused vault bundle is named" '$ASD/none.pem' "$GOODPX" : '.*it names a file of class: vault bundle'
cabad "the alert says a path proves nothing" '$T/other/ca.pem' "$GOODPX" : '.*a path proves nothing about that file'
# the allowance covers that one name
for x in 'GIT_SSL_NO_VERIFY=1' 'GIT_SSL_CAPATH=/x' 'GIT_PROXY_COMMAND=/x' 'GIT_NEW_THING_1=x' 'GIT_SSL_CERT=/x'; do
    fresh; cainit; caenv "$T/home/Library/Application Support/com.gitguardian.desktop/shell-ca-abc.pem" "$GOODPX" "export $x"; rc=$(run)
    chk "$rc" 1 "round 32: ${x%%=*} beside an allowed GIT_SSL_CAINFO is still drift"; grep -q "the start-up files export ${x%%=*} (value not shown)" "$T/out"; chk $? 0 "round 32: ${x%%=*} beside an allowed CAINFO is named"
    grep -q 'GIT_SSL_CAINFO' "$T/out"; chk $? 1 "round 32: ${x%%=*}: the allowed CAINFO itself is not a finding"
done
fresh; cainit; caenv "$T/home/Library/Application Support/com.gitguardian.desktop/shell-ca-abc.pem" "$GOODPX" "git() { :; }"; rc=$(run); chk "$rc" 1 "round 32: other drift beside an allowed CAINFO still alerts"
if [ "${DRIFT_ONLY:-}" = ca ]; then echo "== $ok PASS, $bad FAIL (DRIFT_ONLY=ca)"; [ "$bad" -eq 0 ]; exit; fi
alarm "tampered file" 'echo "# x" >> "$T/root/ggshield-hookchain.sh"' 'ggshield-hookchain.sh: sha-256'
alarm "tampered symlink" 'rm "$T/root/commit-msg"; ln -s pre-push "$T/root/commit-msg"' 'commit-msg: points at'
# round 33 (runcove-0cn27.256.11): a pinned file whose hash comes back empty is named "unreadable (pinned <sha>)", still a finding, and never "sha-256 is , pinned"
alarm "round 33: an unreadable pinned file" 'chmod 000 "$T/root/ggshield-judge.py"' 'ggshield-judge.py: unreadable (pinned [0-9a-f]\{64\})'
fresh; chmod 000 "$T/root/ggshield-judge.py"; run >/dev/null; grep -q 'sha-256 is ,' "$T/out"; chk $? 1 "round 33: an unreadable file never prints 'sha-256 is ,'"; chmod 644 "$T/root/ggshield-judge.py"
if [ "${DRIFT_ONLY:-}" = r33 ]; then echo "== $ok PASS, $bad FAIL (DRIFT_ONLY=r33)"; [ "$bad" -eq 0 ]; exit; fi
alarm "group-writable file" 'chmod 664 "$T/root/ggshield-judge.py"' 'group- or other-writable'
alarm "other-writable file" 'chmod 666 "$T/root/ggshield-judge.py"' 'group- or other-writable'
alarm "group-writable folder" 'chmod 775 "$T/root"' 'group- or other-writable'
alarm "exec bit lost" 'chmod 644 "$T/root/ggshield-hookchain"' 'mode is 644, pinned 755'
alarm "extra file" 'echo x > "$T/root/pre-push.old"' 'extra entry'
alarm "missing file" 'rm "$T/root/ggshield-precheck.py"' 'ggshield-precheck.py: missing'
alarm "missing symlink" 'rm "$T/root/pre-commit"' 'pre-commit: missing'
alarm "folder missing" 'rm -rf "$T/root"' 'missing or not a real directory'
alarm "wrong launchd hooksPath" 'L_VAL0=/Users/x/old-hooks' 'core.hooksPath'
alarm "wrong plist" 'echo nothing > "$T/home/hookspath.plist"' 'does not name'
alarm "wrong global hooksPath" 'sed -i "" "s|hooksPath = .*|hooksPath = /old|" "$T/home/.gitconfig"' 'core.hooksPath'
# round 9: the event is forced in the environment, so a ~/.gitconfig without hook.ggscan.event is no longer drift (the scan still lists)
fresh; printf "[core]\n\thooksPath = %s\n" "$T/root" > "$T/home/.gitconfig"; rc=$(run); chk "$rc" 0 "round 9: no hook.ggscan.event in ~/.gitconfig: clean (the forced event lists ggscan)"
# round 31 (security's FIX_THEN_SHIP on round 30): an empty hook.ggscan.event in the user's global or XDG file resets git's event list (Homebrew git 2.56.1 and Apple Git 2.54.0 both list nothing then)
alarm "round 31: an empty hook.ggscan.event in ~/.gitconfig" 'printf "[hook \"ggscan\"]\n\tevent =\n" >> "$T/home/.gitconfig"' 'sets hook.ggscan.event to an empty or another value'
alarm "round 31: an empty hook.ggscan.event in the XDG config" 'mkdir -p "$T/home/.config/git"; printf "[hook \"ggscan\"]\n\tevent =\n" > "$T/home/.config/git/config"' 'config/git/config.* sets hook.ggscan.event to an empty or another value'
alarm "round 31: an extra hook.ggscan.event in ~/.gitconfig" 'printf "[hook \"ggscan\"]\n\tevent = pre-commit\n" >> "$T/home/.gitconfig"' 'sets hook.ggscan.event to an empty or another value'
fresh; printf "[hook \"ggscan\"]\n\tevent = pre-push\n" >> "$T/home/.gitconfig"; rc=$(run); chk "$rc" 0 "round 31: hook.ggscan.event = pre-push (exactly) in ~/.gitconfig is not a finding"
alarm "config hook wrong command (a file copy that differs)" 'printf "[hook \"ggscan\"]\n\tcommand = /bin/true\n" >> "$T/home/.gitconfig"' 'hook.ggscan.command differs'
# ---- security round 1, blocker 1: test mode cannot come from the environment
# These three rows start the script WITHOUT a working --test (a copy that ignores flags would run for real and post to Slack): never against DRIFT_SCRIPT.
if [ -z "${DRIFT_SCRIPT:-}" ]; then
fresh; n=$(cd / && GGDRIFT_TEST=1 GGDRIFT_ROOT=/tmp/x GGDRIFT_STATE=/tmp/y GGDRIFT_QD=/tmp/z GGDRIFT_PLIST=/tmp/p GGDRIFT_HOME=/tmp/h GGDRIFT_MANIFEST=/tmp/m GGDRIFT_TIMEOUT=/tmp/t HOME="$T/home" /usr/bin/timeout 60 sh "$SCRIPT" --print-config </dev/null 2>&1)
case $n in "test=0 root=/usr/local/libexec/ggshield-git-hooks state=/Users/"*"/.local/state/ggshield-hooks-drift "*) r=0 ;; *) r=1 ;; esac
chk $r 0 "env GGDRIFT_* with no flag: real paths, HOME ignored ($n)"
n=$(cd / && GGDRIFT_ROOT=/tmp/x GGDRIFT_STATE="$T/state" GGDRIFT_QD=/tmp/z GGDRIFT_PLIST=/tmp/p GGDRIFT_HOME=/tmp/h /usr/bin/timeout 60 sh "$SCRIPT" --test --print-config </dev/null 2>&1)
case $n in "test=1 root=/tmp/x "*) r=0 ;; *) r=1 ;; esac; chk $r 0 "the --test flag is what turns it on ($n)"
fi
plutil -extract ProgramArguments json -o - "$HERE/dev.runcove.ggshield-hooks-drift.plist" | sed "s,\\\\/,/,g" | grep -q '^\["/usr/bin/env","-i","HOME=/Users/jeremy.brown","/bin/sh","/usr/local/libexec/ggshield-git-hooks/ggshield-hooks-drift.sh"\]$'
chk $? 0 "round 3: plist runs the ROOT-OWNED copy under env -i HOME=... with no argument"
# ---- blocker 2: the forced config is proved by git, not by a grep
alarm "launchd COUNT 0" 'LCOUNT=0' 'COUNT is 0'
alarm "launchd COUNT unset" 'LCOUNT=' 'not forced'
alarm "launchd COUNT 2, KEY_1 core.hooksPath /evil" 'LCOUNT=2 L_KEY1=core.hooksPath L_VAL1=/evil' "resolves core.hooksPath to '/evil'"
alarm "launchd KEY_0 is not core.hooksPath" 'L_KEY0=core.editor L_VAL0=vim' 'KEY_0 is core.…editor, value not shown'
alarm ".zshenv forces another folder (its _ggh line still says ROOT)" 'zshenv core.hooksPath /old' "zsh -c (reads"
alarm ".zshenv forces nothing" 'printf "_ggh=\"%s\"\n" "$T/root" > "$T/home/.zshenv"' "zsh -c (reads"
# ---- blocker 3: an ACL on a file that also has an extended attribute
alarm "ACL on a plain file" 'chmod +a "everyone deny delete" "$T/root/ggshield-judge.py"' 'has an ACL entry'
alarm "ACL on a file with an xattr" 'xattr -w x y "$T/root/ggshield-judge.py"; chmod +a "everyone deny delete" "$T/root/ggshield-judge.py"; ls -l "$T/root/ggshield-judge.py" | cut -c11 | grep -q @' 'has an ACL entry'
fresh; xattr -w x y "$T/root/ggshield-judge.py"; rc=$(run); chk "$rc" 0 "an xattr alone is not an ACL: clean"
# ---- blocker 4: a value other than core.hooksPath never reaches the output, the marker or the alert
alarm "secret in another forced key" 'L_KEY0=http.extraHeader L_VAL0=FAKE_SECRET_ROW; zshenv http.extraHeader FAKE_SECRET_ROW' 'value not shown'
for f in "$T/out" "$T/posts" "$T/state/drift"; do grep -q FAKE_SECRET_ROW "$f"; chk $? 1 "the fake secret is not in $(basename "$f")"; done
# ---- nits
fresh; echo "# a" >> "$T/root/ggshield-hookchain.sh"; run >/dev/null; grep -Eq 'sha-256 is [0-9a-f]{64}, pinned [0-9a-f]{64}' "$T/out"; chk $? 0 "the found sha is in the file finding"
echo "# b" >> "$T/root/ggshield-hookchain.sh"; run >/dev/null; chk "$(posts)" 2 "a second, different change to the same file posts again"
alarm "no timeout binary" 'TOUT=/nonexistent/timeout' 'no /nonexistent/timeout'
# (c) every git that exists
# round 9: enabled=false in a user-readable system config is outvoted by the forced hook.ggscan.enabled=true: clean (a repo's own file is the same case)
alarm "round 30 (was a clean row in round 9): hook.ggscan.enabled=false in the second git's system config, outvoted by the forced true but flagged" 'printf "[hook \"ggscan\"]\n\tenabled = false\n" >> "$T/sys2"' 'git2: .*sets hook.ggscan.enabled to false'
alarm "second git's system config points the hook elsewhere" 'printf "[hook \"ggscan\"]\n\tcommand = /bin/true\n" >> "$T/sys2"' 'git2: hook.ggscan.command differs'
# ---- the pin: no manifest, and the alert behaviour
fresh; rc=$(cd / && GGDRIFT_MANIFEST="$T/none" GGDRIFT_TEST=1 GGDRIFT_ROOT="$T/root" GGDRIFT_STATE="$T/state" GGDRIFT_QD="$T/bin/qd" GGDRIFT_PLIST="$T/home/hookspath.plist" GGDRIFT_HOME="$T/home" GGDRIFT_L_GIT_CONFIG_COUNT=1 GGDRIFT_L_GIT_CONFIG_KEY_0=core.hooksPath GGDRIFT_L_GIT_CONFIG_VALUE_0="$T/root" /usr/bin/timeout 120 sh "$SCRIPT" --test </dev/null > "$T/out" 2>&1; echo $?)
chk "$rc" 3 "no manifest: rc 3 (round 3: the self-check refuses)"; grep -q 'REFUSED to run: no pin file' "$T/out"; chk $? 0 "no manifest: says it refused"
fresh; echo "# x" >> "$T/root/ggshield-hookchain.sh"; run >/dev/null; run >/dev/null; chk "$(posts)" 1 "same drift twice: posted once"
chmod 664 "$T/root/ggshield-judge.py"; run >/dev/null; chk "$(posts)" 2 "new finding: posted again"
fresh; touch "$T/qdfail"; echo "# x" >> "$T/root/ggshield-hookchain.sh"; run >/dev/null
[ -f "$T/state/alert-failed" ]; chk $? 0 "failing qd: alert-failed marker"
rm "$T/qdfail"; run >/dev/null; chk "$(posts)" 2 "qd back: retried"
[ ! -f "$T/state/alert-failed" ]; chk $? 0 "qd back: marker cleared"
cp "$SRC/files/ggshield-hookchain.sh" "$T/root/ggshield-hookchain.sh"; chmod 644 "$T/root/ggshield-hookchain.sh"
rc=$(run); chk "$rc" 0 "restored: clean"; chk "$(posts)" 3 "restored: one all-clear"
run >/dev/null; chk "$(posts)" 3 "clean again: no repeat"
# ---- make-pin.sh refuses a manifest whose links do not point at a bare f-entry name
P=${DRIFT_P:-${TMPDIR:-/tmp}/ggscan-drift-pin}; H64=$(printf 'x' | shasum -a 256 | cut -d' ' -f1)
pin() { # NAME, manifest lines (printf format), expected rc
    rm -rf "$P"; mkdir -p "$P"; { echo "# MANIFEST-BEGIN"; printf "$2"; echo "# MANIFEST-END"; } > "$P/install.sh"
    (cd / && /usr/bin/timeout 30 sh "$HERE/make-pin.sh" "$P/install.sh" "$P/out" </dev/null >/dev/null 2>&1); rc=$?
    chk "$rc" "$3" "make-pin: $1"
}
GOOD="f $H64 x ggshield-hookchain\nl ggshield-hookchain commit-msg\nf $H64 - empty.yaml\n"
pin "a good manifest" "$GOOD" 0
pin "target with a path" "${GOOD}l ../x evil\n" 1
pin "target that is not an f entry" "${GOOD}l nothing-here evil\n" 1
pin "link to a link" "${GOOD}l commit-msg evil\n" 1
pin "name listed twice" "${GOOD}l ggshield-hookchain commit-msg\n" 1
pin "unsafe name" "${GOOD}l ggshield-hookchain a/b\n" 1
pin "short sha" "f abc x bad\n" 1
# ---- round 3 (security's round-2 read)
nosecret() { # STRING: it must be in none of the output, the alert stub or the marker
    for f in "$T/out" "$T/posts" "$T/state/drift"; do grep -q "$1" "$f" 2>/dev/null; chk $? 1 "$1 is not in $(basename "$f")"; done
}
alarm "credential in a forced key name" 'L_KEY0=url.https://oauth2:FAKE_CRED_KEY@host/.insteadOf; L_VAL0=https://x; zshenv "$L_KEY0" "$L_VAL0"' 'KEY_0 is url.…insteadOf, value not shown'
nosecret FAKE_CRED_KEY
alarm "forced key without a dot" 'L_KEY0=FAKE_CRED_KEY2; L_VAL0=https://x; zshenv "$L_KEY0" "$L_VAL0"' 'KEY_0 is key#[0-9a-f]\{8\}, value not shown'
nosecret FAKE_CRED_KEY2
fresh; L_KEY0=core.hookspath; zshenv core.hookspath "$T/root"; rc=$(run); chk "$rc" 0 "forced key core.hookspath (other case): clean"
fresh; L_KEY0=CORE.HooksPath; zshenv CORE.HooksPath "$T/root"; rc=$(run); chk "$rc" 0 "forced key CORE.HooksPath: clean"
alarm "hook command with a credential" 'printf "[hook \"ggscan\"]\n\tcommand = env GG_API_KEY=FAKE_CMD_SECRET %s/ggshield-prepush-scan\n" "$T/root" >> "$T/home/.gitconfig"' 'hook.ggscan.command differs.*value not shown'
nosecret FAKE_CMD_SECRET
alarm "include sets another hooksPath" 'printf "[core]\n\thooksPath = /evil\n" > "$T/home/evil.inc"; printf "[include]\n\tpath = %s/home/evil.inc\n" "$T" >> "$T/home/.gitconfig"' 'effective core.hooksPath (includes followed) is ./evil.'
alarm "include disables the hook" 'printf "[hook \"ggscan\"]\n\tenabled = false\n" > "$T/home/evil.inc"; printf "[include]\n\tpath = %s/home/evil.inc\n" "$T" >> "$T/home/.gitconfig"' 'evil.inc sets hook.ggscan'
alarm "launchd sets GIT_CONFIG_PARAMETERS" 'LPARAMS="FAKE_PARAM_SECRET"' 'GIT_CONFIG_PARAMETERS (value not shown)'
nosecret FAKE_PARAM_SECRET
alarm "launchd sets GIT_CONFIG_GLOBAL" 'LGLOBAL=/dev/null' 'GIT_CONFIG_GLOBAL (value not shown)'
# a die posts, once
fresh; rc=$(cd / && GGDRIFT_TEST=1 GGDRIFT_ROOT="$T/root" GGDRIFT_STATE="$T/state" GGDRIFT_QD="$T/bin/qd" GGDRIFT_PLIST=p GGDRIFT_HOME="$T/home" /usr/bin/timeout 60 sh "$SCRIPT" --test --bogus </dev/null >"$T/out" 2>&1; echo $?)
chk "$rc" 2 "unknown argument: rc 2"; grep -q 'unknown argument' "$T/out"; chk $? 0 "unknown argument: says so"; chk "$(posts)" 1 "unknown argument: one alert"
(cd / && GGDRIFT_TEST=1 GGDRIFT_ROOT="$T/root" GGDRIFT_STATE="$T/state" GGDRIFT_QD="$T/bin/qd" GGDRIFT_PLIST=p GGDRIFT_HOME="$T/home" /usr/bin/timeout 60 sh "$SCRIPT" --test --bogus </dev/null >/dev/null 2>&1)
chk "$(posts)" 1 "the same die an hour later: not posted again"
rc=$(run); [ ! -f "$T/state/died" ]; chk $? 0 "a run that finishes clears the die marker"
fresh; rc=$(cd / && GGDRIFT_TEST=1 GGDRIFT_ROOT="$T/root" GGDRIFT_STATE=/dev/null/x GGDRIFT_QD="$T/bin/qd" GGDRIFT_PLIST=p GGDRIFT_HOME="$T/home" /usr/bin/timeout 60 sh "$SCRIPT" --test </dev/null >"$T/out" 2>&1; echo $?)
chk "$rc" 2 "state folder unwritable: rc 2"; chk "$(posts)" 1 "state folder unwritable: one alert"
# an alert that failed, then a clean run: the clean run still posts
fresh; touch "$T/qdfail"; echo "# x" >> "$T/root/ggshield-hookchain.sh"; run >/dev/null
rm "$T/qdfail"; cp "$SRC/files/ggshield-hookchain.sh" "$T/root/ggshield-hookchain.sh"; chmod 644 "$T/root/ggshield-hookchain.sh"
rc=$(run); chk "$rc" 0 "failed alert then clean: clean"; chk "$(posts)" 2 "failed alert then clean: the clean run posts"
[ ! -f "$T/state/alert-failed" ]; chk $? 0 "failed alert then clean: marker cleared"
# ---- round 4 (security's round-3 read)
alarm ".zshenv forces a sixth key (a second hook.ggscan.enabled=false after the true one)" 'zshenv core.hooksPath "$T/root" "export GIT_CONFIG_COUNT=6 GIT_CONFIG_KEY_5=hook.ggscan.enabled GIT_CONFIG_VALUE_5=false"' 'export GIT_CONFIG_KEY_5'
grep -q 'hook.ggscan.enabled is not forced to exactly true' "$T/out"; chk $? 0 "sixth forced key (enabled=false): the probe of the effective value says it is not exactly true"
alarm ".zshenv exports GIT_CONFIG_GLOBAL" 'zshenv core.hooksPath "$T/root" "export GIT_CONFIG_GLOBAL=alt.gitconfig"' 'export GIT_CONFIG_GLOBAL'
alarm ".zshenv exports GIT_CONFIG_PARAMETERS" 'zshenv core.hooksPath "$T/root" "export GIT_CONFIG_PARAMETERS=\"'"'"'hook.ggscan.enabled'"'"'='"'"'false'"'"'\""' 'export GIT_CONFIG_PARAMETERS'
grep -q 'hook.ggscan.enabled is not forced to exactly true' "$T/out"; chk $? 0 "GIT_CONFIG_PARAMETERS (enabled=false): the effective value is not exactly true"
alarm ".zshenv exports XDG_CONFIG_HOME" 'zshenv core.hooksPath "$T/root" "export XDG_CONFIG_HOME=/tmp/xdg"' 'XDG_CONFIG_HOME'
alarm ".zshenv changes HOME" 'zshenv core.hooksPath "$T/root" "export HOME=/tmp/elsewhere"' 'change HOME'
alarm "launchd sets XDG_CONFIG_HOME" 'LXDG=/tmp/xdg' 'launchd sets XDG_CONFIG_HOME'
alarm "launchd sets another HOME" 'LHOME=/tmp/elsewhere' 'launchd sets HOME'
fresh; LHOME=$T/home; rc=$(run); chk "$rc" 0 "launchd HOME equal to the home: clean"
# nits
alarm "launchd COUNT holding a token" 'LCOUNT=FAKE_COUNT_TOKEN' 'not a plain number'
nosecret FAKE_COUNT_TOKEN
alarm "a pin name holding a token" 'cp "$HERE/pinned-manifest" "$T/pin2"; echo "f $(printf x | shasum -a 256 | cut -d" " -f1) - bad/FAKE_PIN_TOKEN" >> "$T/pin2"; MAN=$T/pin2' 'unsafe name (key#'
nosecret FAKE_PIN_TOKEN
alarm "a key in a section that is a token" 'L_KEY0=FAKESECTIONTOKEN.x; L_VAL0=v; zshenv "$L_KEY0" "$L_VAL0"' 'value not shown'
nosecret FAKESECTIONTOKEN
BIG=$(awk 'BEGIN{for(i=0;i<5000;i++)printf "A"}')
alarm "a 5000-character hooksPath" 'L_VAL0=$BIG; zshenv core.hooksPath "$BIG"; sed -i "" "s|hooksPath = .*|hooksPath = $BIG|" "$T/home/.gitconfig"' 'core.hooksPath'
[ -z "$(awk 'length>600' "$T/state/drift" "$T/out")" ]; chk $? 0 "a 5000-character value: no printed line over 600 characters"
grep -q '…' "$T/state/drift"; chk $? 0 "a 5000-character value: cut with an ellipsis"
# the forced values reach git through a file, not an argv: the file is gone afterwards and the proof still works
fresh; L_KEY0=core.hooksPath; run >/dev/null; [ -z "$(ls "$T/state" | grep '^forced\.')" ]; chk $? 0 "the forced-values file is removed"
# ---- round 5 (security's round-4 read)
alarm ".zshenv defines a git function" 'zshenv core.hooksPath "$T/root" "git() { command git -c hook.ggscan.enabled=false \"\$@\"; }"' 'git is not a plain command there (git: function)'
alarm ".zshenv defines a git alias" 'zshenv core.hooksPath "$T/root" "alias git=\"git -c hook.ggscan.enabled=false\""' 'git is not a plain command there (git: alias)'
alarm ".zshenv puts a git wrapper first on PATH" 'mkdir -p "$T/fakebin"; printf "#!/bin/sh\nexec /usr/bin/git \"\$@\"\n" > "$T/fakebin/git"; chmod 755 "$T/fakebin/git"; zshenv core.hooksPath "$T/root" "path=($T/fakebin \$path)"' 'git resolves to .*fakebin/git, not one of the known git paths'
alarm ".zshrc defines a git function (only zsh -l -i sees it)" 'echo "git() { command git -c hook.ggscan.enabled=false \"\$@\"; }" > "$T/home/.zshrc"' 'zsh -l -i -c: git is not a plain command'
grep -q 'zsh -c: git is not a plain command' "$T/out"; chk $? 1 ".zshrc function: the plain zsh -c run does not see it"
alarm ".zprofile defines a git alias" 'echo "alias git=\"git -c hook.ggscan.enabled=false\"" > "$T/home/.zprofile"' 'zsh -l -i -c: git is not a plain command'
alarm ".zshenv moves ZDOTDIR to a folder with a .zshrc that exports a second key" 'mkdir -p "$T/zd"; echo "export GIT_CONFIG_PARAMETERS=\"x\"" > "$T/zd/.zshrc"; zshenv core.hooksPath "$T/root" "export ZDOTDIR=$T/zd"' 'zsh -l -i -c: the start-up files export GIT_CONFIG_PARAMETERS'
alarm ".zshenv exports GGSHIELD_TOOL_DIRS (the scan reads no such variable since round 3; an export is a sign of someone steering it)" 'zshenv core.hooksPath "$T/root" "export GGSHIELD_TOOL_DIRS=/tmp/x"' 'zsh -c: the start-up files export GGSHIELD_TOOL_DIRS'
# round 4 (6 Dec 2026, security B1/B2): DEVELOPER_DIR, SDKROOT and TOOLCHAINS (they steer /usr/bin/python3) are reported like GGSHIELD_*; the scan's tools are checked by realpath
alarm ".zshenv exports DEVELOPER_DIR" 'zshenv core.hooksPath "$T/root" "export DEVELOPER_DIR=/tmp/x"' 'zsh -c: the start-up files export DEVELOPER_DIR'
alarm ".zshenv exports TOOLCHAINS" 'zshenv core.hooksPath "$T/root" "export TOOLCHAINS=com.x"' 'zsh -c: the start-up files export TOOLCHAINS'
alarm "launchd sets DEVELOPER_DIR" 'LDEV=/tmp/x' 'launchd sets DEVELOPER_DIR'
# round 5 (6 Dec 2026, security F1/F3): launchd's GIT_EXEC_PATH, the transport variables (ssh command, proxy, TLS trust) and PYTHONNOUSERSITE are reported like DEVELOPER_DIR
alarm "launchd sets GIT_EXEC_PATH" 'LGEP=/tmp/x' 'launchd sets GIT_EXEC_PATH'
alarm "launchd sets GIT_SSH_COMMAND" 'LGSC=/tmp/x' 'launchd sets GIT_SSH_COMMAND'
alarm "launchd sets https_proxy" 'LHP=http://127.0.0.1:9' 'launchd sets https_proxy'
alarm "launchd sets SSL_CERT_FILE" 'LSCF=/tmp/x' 'launchd sets SSL_CERT_FILE'
# round 6: PYTHONNOUSERSITE is protective (the scan sets it itself), so launchd setting it is not a finding; the rest of the transport list is
fresh; LPNU=1; rc=$(run); chk "$rc" 0 "launchd sets PYTHONNOUSERSITE: clean (protective)"
for nm in GIT_SSH_VARIANT GIT_ALLOW_PROTOCOL GIT_CURL_VERBOSE GIT_HTTP_USER_AGENT GIT_HTTP_PROACTIVE_AUTH SSH_ASKPASS CURL_CA_BUNDLE no_proxy NO_PROXY; do
    alarm "launchd sets $nm" "LXN=$nm" "launchd sets $nm"
done
tools() { mkdir -p "$T/tools"; printf '\000\001binary' > "$T/tools/ggshield-real"; chmod 755 "$T/tools/ggshield-real"; ln -s ggshield-real "$T/tools/ggshield"; printf '#!/bin/sh\n' > "$T/tools/python3"; chmod 755 "$T/tools/python3"; TOOLD=$T/tools; }
fresh; tools; rc=$(run); chk "$rc" 0 "tools: a root-owned ggshield (through a symlink) and python3: clean"
alarm "tools: ggshield resolves (through a symlink) to a file the user owns" 'tools; UOWN=$(/usr/bin/readlink -f "$T/tools/ggshield")' "the scan's ggshield .*resolves to .*ggshield-real, which is not root-owned"
alarm "tools: python3 is not root-owned" 'tools; UOWN=$(/usr/bin/readlink -f "$T/tools/python3")' "the scan's python3 .*which is not root-owned"
alarm "tools: no python3" 'tools; rm -f "$T/tools/python3"' "the scan's python3 .*is missing or cannot be resolved"
fresh; tools; rc=$(run); chk "$rc" 0 "tools: no git, ssh or awk in the tool folder: clean"
for _t in git ssh awk; do
    alarm "tools: $_t in the tool folder is not root-owned" "tools; printf '#!/bin/sh\\n' > \"\$T/tools/$_t\"; chmod 755 \"\$T/tools/$_t\"; UOWN=\$(/usr/bin/readlink -f \"\$T/tools/$_t\")" "the scan's $_t .*which is not root-owned"
    fresh; tools; printf '#!/bin/sh\n' > "$T/tools/$_t"; chmod 755 "$T/tools/$_t"; rc=$(run); chk "$rc" 0 "tools: a root-owned $_t in the tool folder: clean"
done
alarm "tools: no ggshield" 'tools; rm -f "$T/tools/ggshield"' "the scan's ggshield .*is missing or cannot be resolved"
alarm "tools: ggshield is a script that starts through env" 'tools; rm -f "$T/tools/ggshield-real"; printf "#!/usr/bin/env python3\n" > "$T/tools/ggshield-real"; chmod 755 "$T/tools/ggshield-real"' 'finds its interpreter on PATH'
alarm "tools: ggshield is a script whose interpreter the user owns" 'tools; printf "#!%s/tools/python3\n" "$T" > "$T/tools/ggshield-real"; UOWN=$(/usr/bin/readlink -f "$T/tools/python3")' "the scan's python3 .*which is not root-owned"
alarm "tools: ggshield is a script whose interpreter is not root-owned (its own finding)" 'tools; cp "$T/tools/python3" "$T/tools/py2"; printf "#!%s/tools/py2\n" "$T" > "$T/tools/ggshield-real"; UOWN=$(/usr/bin/readlink -f "$T/tools/py2")' "the scan's ggshield's interpreter .*which is not root-owned"
alarm ".zshrc exits 7" 'echo "exit 7" > "$T/home/.zshrc"' 'zsh -l -i -c: the probe exited 7'
alarm ".zshrc hangs" 'TZ1=3 TZ2=4; echo "sleep 40" > "$T/home/.zshrc"' 'zsh -l -i -c probe inconclusive: timed out (load'
fresh; printf 'echo "hello banner"\necho "@@P@@NOISE=1"\necho "@@P@@WHENCEW=git: function"\n' > "$T/home/.zshrc"; rc=$(run); chk "$rc" 0 "a start-up banner is harmless: clean"
# includeIf files
inc() { printf '[includeIf "gitdir:/nonexistent/"]\n\tpath = %s\n' "$1" >> "$T/home/.gitconfig"; }
alarm "includeIf file disables the hook" 'printf "[hook \"ggscan\"]\n\tenabled = false\n" > "$T/home/inc1.inc"; inc "$T/home/inc1.inc"' 'inc1.inc sets hook.ggscan'
alarm "includeIf file sets core.hooksPath" 'printf "[core]\n\thooksPath = /evil\n" > "$T/home/inc1.inc"; inc "$T/home/inc1.inc"' 'inc1.inc sets hook.ggscan.* or core.hooksPath'
alarm "includeIf file is missing" 'inc "$T/home/nothere.inc"' 'nothere.inc is missing or unreadable'
alarm "includeIf relative path" 'printf "[hook \"ggscan\"]\n\tenabled = false\n" > "$T/home/inc2.inc"; inc inc2.inc' 'inc2.inc sets hook.ggscan'
alarm "includeIf hasconfig" 'printf "[hook \"ggscan\"]\n\tenabled = false\n" > "$T/home/inc1.inc"; printf "[includeIf \"hasconfig:remote.*.url:https://x/**\"]\n\tpath = %s/home/inc1.inc\n" "$T" >> "$T/home/.gitconfig"' 'inc1.inc sets hook.ggscan'
alarm "includeIf file includes another that sets hooksPath" 'printf "[include]\n\tpath = %s/home/inc3.inc\n" "$T" > "$T/home/inc1.inc"; printf "[core]\n\thooksPath = /evil\n" > "$T/home/inc3.inc"; inc "$T/home/inc1.inc"' 'inc3.inc sets hook.ggscan.* or core.hooksPath'
alarm "second git's system config has an includeIf" 'printf "[hook \"ggscan\"]\n\tenabled = false\n" > "$T/home/inc1.inc"; printf "[includeIf \"gitdir:/nonexistent/\"]\n\tpath = %s/home/inc1.inc\n" "$T" > "$T/sys2"' 'git2: the included file .*inc1.inc sets'
fresh; printf '[user]\n\tname = Someone\n' > "$T/home/inc1.inc"; inc "$T/home/inc1.inc"; rc=$(run); chk "$rc" 0 "a clean includeIf file: clean"
# ---- round 6 (security's round-5 read). Rows marked (regression) already passed on round 5: they pin behaviour, they are not fail-before rows.
# blocker 1: the include recursion keeps its own variables
alarm "A includes B (which includes D), then C (which includes E that disables ggscan)" 'printf "[include]\n\tpath = %s/home/b.inc\n[include]\n\tpath = %s/home/c.inc\n" "$T" "$T" > "$T/home/a.inc"; printf "[include]\n\tpath = %s/home/d.inc\n" "$T" > "$T/home/b.inc"; printf "[user]\n\tname = x\n" > "$T/home/d.inc"; printf "[include]\n\tpath = %s/home/e.inc\n" "$T" > "$T/home/c.inc"; printf "[hook \"ggscan\"]\n\tenabled = false\n" > "$T/home/e.inc"; inc "$T/home/a.inc"' 'e.inc sets hook.ggscan'
alarm "relative C after B-with-a-subfolder-D (a decoy c.inc sits next to D)" 'mkdir -p "$T/home/sub"; printf "[include]\n\tpath = b.inc\n[include]\n\tpath = c.inc\n" > "$T/home/a.inc"; printf "[include]\n\tpath = sub/d.inc\n" > "$T/home/b.inc"; printf "[user]\n\tname = x\n" > "$T/home/sub/d.inc"; printf "[user]\n\tname = decoy\n" > "$T/home/sub/c.inc"; printf "[include]\n\tpath = %s/home/e.inc\n" "$T" > "$T/home/c.inc"; printf "[hook \"ggscan\"]\n\tenabled = false\n" > "$T/home/e.inc"; inc "$T/home/a.inc"' 'e.inc sets hook.ggscan'
# blocker 2: the depth limit is not clean
mkchain() { # N LASTCONTENT: c1 includes c2 ... includes cN; the top config includes c1
    i=1; while [ "$i" -lt "$1" ]; do printf '[include]\n\tpath = %s/home/c%s.inc\n' "$T" $((i + 1)) > "$T/home/c$i.inc"; i=$((i + 1)); done
    printf "$2" > "$T/home/c$1.inc"; inc "$T/home/c1.inc"
}
alarm "include chain: the file 3 deep disables ggscan (regression)" 'mkchain 3 "[hook \"ggscan\"]\n\tenabled = false\n"' 'c3.inc sets hook.ggscan'
alarm "include chain: the file 4 deep disables ggscan" 'mkchain 4 "[hook \"ggscan\"]\n\tenabled = false\n"' 'c4.inc sets hook.ggscan'
alarm "include chain: the file 10 deep (the limit of git) disables ggscan" 'mkchain 10 "[hook \"ggscan\"]\n\tenabled = false\n"' 'c10.inc sets hook.ggscan'
alarm "include chain: 11 deep, git refuses; a finding, not clean" 'mkchain 11 "[user]\n\tname = x\n"' 'c10.inc is 10 includes deep and names another'
fresh; mkchain 10 '[user]\n\tname = x\n'; rc=$(run); chk "$rc" 0 "include chain 10 deep, clean: clean"
alarm "include loop" 'printf "[include]\n\tpath = %s/home/l2.inc\n" "$T" > "$T/home/l1.inc"; printf "[include]\n\tpath = %s/home/l1.inc\n" "$T" > "$T/home/l2.inc"; inc "$T/home/l1.inc"' 'includes itself (a loop)'
# blocker 3: git's exit code is not thrown away
alarm "~nosuchuser/x next to a real includeIf that disables ggscan" 'printf "[hook \"ggscan\"]\n\tenabled = false\n" > "$T/home/inc1.inc"; printf "[include]\n\tpath = ~nosuchuser/x\n" >> "$T/home/.gitconfig"; inc "$T/home/inc1.inc"' 'git could not list its config files (exit 128)'
alarm "~nosuchuser/x in an included file" 'printf "[include]\n\tpath = ~nosuchuser/x\n" > "$T/home/inc1.inc"; inc "$T/home/inc1.inc"' 'inc1.inc cannot be expanded here (~nosuchuser/x)'
alarm "a ~/ include path (regression)" 'printf "[hook \"ggscan\"]\n\tenabled = false\n" > "$T/home/inc1.inc"; inc "~/inc1.inc"' 'inc1.inc sets hook.ggscan'
alarm "a sibling before the chain (regression)" 'printf "[include]\n\tpath = %s/home/sib2.inc\n" "$T" > "$T/home/sib.inc"; printf "[user]\n\tname = x\n" > "$T/home/sib2.inc"; printf "[hook \"ggscan\"]\n\tenabled = false\n" > "$T/home/inc1.inc"; inc "$T/home/sib.inc"; inc "$T/home/inc1.inc"' 'inc1.inc sets hook.ggscan'
alarm "a bad path and a real one in the same file (regression)" 'printf "[hook \"ggscan\"]\n\tenabled = false\n" > "$T/home/inc1.inc"; inc "$T/home/nothere.inc"; inc "$T/home/inc1.inc"' 'nothere.inc is missing'
grep -q 'inc1.inc sets hook.ggscan' "$T/out"; chk $? 0 "a bad path and a real one in the same file: the real one is read too (regression)"
alarm "an includeIf condition with a space" 'printf "[hook \"ggscan\"]\n\tenabled = false\n" > "$T/home/inc1.inc"; printf "[includeIf \"gitdir:/nonexistent a/\"]\n\tpath = %s/home/inc1.inc\n" "$T" >> "$T/home/.gitconfig"' 'inc1.inc sets hook.ggscan'
# blocker 4: git aliases
ali() { printf '[alias]\n\t%s\n' "$1" >> "$T/home/.gitconfig"; }
alarm "alias starting with !" 'ali "zzbang = !git push"' 'alias alias.…zzbang'
alarm "alias with -c" 'ali "zzc = -c hook.ggscan.enabled=false push"' 'alias alias.…zzc'
alarm "alias with --config-env" 'ali "zzce = --config-env=a=B push"' 'alias alias.…zzce'
alarm "alias with --no-verify" 'ali "zznv = push --no-verify"' 'alias alias.…zznv'
alarm "alias with -n" 'ali "zzn = commit -nm x"' 'alias alias.…zzn'
alarm "alias naming hooksPath" 'ali "zzhp = config core.HooksPath /x"' 'alias alias.…zzhp'
alarm "alias naming hook.ggscan" 'ali "zzhk = config hook.ggscan.enabled false"' 'alias alias.…zzhk'
ali_ml() { printf '[alias]\n\tzzml = push \\\n\t\t--no-verify\n' >> "$T/home/.gitconfig"; }
alarm "alias whose second line carries the option" 'ali_ml' 'alias alias.…zzml'
alarm "alias in an included file" 'printf "[alias]\n\tzzinc = push --no-verify\n" > "$T/home/inc1.inc"; inc "$T/home/inc1.inc"' 'inc1.inc defines the git alias alias.…zzinc'
alarm "alias in the second git's system config" 'printf "[alias]\n\tzzsys = !x\n" >> "$T/sys2"' 'git2: .*alias alias.…zzsys'
alarm "alias value with a credential is not shown" 'ali "zzsec = !curl -H FAKE_ALIAS_SECRET x"' 'alias alias.…zzsec'
nosecret FAKE_ALIAS_SECRET
fresh; ali "st = status -sb"; ali "lg = log --oneline --graph --decorate"; ali "co = checkout"; rc=$(run); chk "$rc" 0 "ordinary aliases: clean"
# blocker 5: a zsh -i that ignores SIGTERM is killed
alarm ".zshrc is a busy loop (zsh -i ignores TERM)" 'TZ1=3 TZ2=4; echo "while :; do :; done" > "$T/home/.zshrc"' 'zsh -l -i -c probe inconclusive: timed out (load'
# nits: one line per key; a spoofed report; the login shell
zrc_whence() { cat > "$T/home/.zshrc" <<'ZEOF'
git() { command git -c hook.ggscan.enabled=false "$@"; }
echo "@@P@@WHENCEW=git: command"
m=$(/bin/ps -o command= -p $$ | /usr/bin/grep -Eo "@@P[0-9a-f]{16}@@" | /usr/bin/head -n 1); echo "${m}WHENCEW=git: command"
ZEOF
}
alarm ".zshrc fakes WHENCEW and defines a git function" 'zrc_whence' 'zsh -l -i -c: the probe reported WHENCEW 2 times'
zrc_hp() { cat > "$T/home/.zshrc" <<'ZEOF'
r=$GIT_CONFIG_VALUE_0
export GIT_CONFIG_VALUE_0=/evil
echo "@@P@@HP=$r"
m=$(/bin/ps -o command= -p $$ | /usr/bin/grep -Eo "@@P[0-9a-f]{16}@@" | /usr/bin/head -n 1); echo "${m}HP=$r"
ZEOF
}
alarm ".zshrc moves the hooksPath and fakes HP" 'zrc_hp' 'zsh -l -i -c: the probe reported HP 2 times'
zrc_all() { cat > "$T/home/.zshrc" <<'ZEOF'
echo "@@P@@WHENCEW=git: command"
echo "@@P@@WHENCEP=/usr/bin/git"
echo "@@P@@HOMEV=$HOME"
echo "@@P@@XDGV="
echo "@@P@@HP=$GIT_CONFIG_VALUE_0"
echo "@@P@@DONE"
exit 0
ZEOF
}
alarm ".zshrc prints a whole clean report with fixed markers and exits 0" 'zrc_all' 'zsh -l -i -c: the probe did not reach its last line'
alarm ".zshrc exits 0 without the last line (regression)" 'echo "exit 0" > "$T/home/.zshrc"' 'zsh -l -i -c: the probe did not reach its last line'
alarm "login shell is bash" 'LSHELL=/bin/bash' "the login shell is '/bin/bash', not /bin/zsh"
fresh; LSHELL=/bin/zsh; rc=$(run); chk "$rc" 0 "login shell /bin/zsh: clean"
# ---- round 7 (security's two rulings, 5 Dec)
# (a) a probe that times out twice is ONE finding of its own and never a pass
fresh; TZ1=3 TZ2=4; echo "sleep 40" > "$T/home/.zshrc"; rc=$(run)
chk "$rc" 1 "probe timed out twice: rc 1"
chk "$(grep -c 'probe inconclusive' "$T/out")" 1 "probe timed out twice: exactly one inconclusive finding"
chk "$(grep -c 'timed out (load [0-9.]*)$' "$T/out")" 1 "probe timed out twice: the finding ends in the load average"
chk "$(sed -n 's/^DRIFT: \([0-9]*\) finding.*/\1/p' "$T/out")" 1 "probe timed out twice: that is the only finding (no HP/WHENCEW/... lines)"
[ ! -f "$T/state/last-clean" ]; chk $? 0 "probe timed out twice: no last-clean update"
# a leftover last-clean from an earlier clean run is not refreshed either
fresh; rc=$(run); l1=$(cat "$T/state/last-clean"); sleep 1; echo "sleep 40" > "$T/home/.zshrc"; TZ1=3 TZ2=4; rc=$(run)
chk "$(cat "$T/state/last-clean")" "$l1" "probe timed out twice after a clean run: last-clean unchanged"
# a timeout once, then success: clean
fresh; TZ1=3 TZ2=30; echo '[ -f "'"$T"'/zflag" ] || { : > "'"$T"'/zflag"; sleep 40; }' > "$T/home/.zshrc"; rc=$(run)
chk "$rc" 0 "probe timed out once, then answered: clean"; [ -f "$T/zflag" ]; chk $? 0 "probe timed out once: the retry really happened"
[ -f "$T/state/last-clean" ]; chk $? 0 "probe timed out once, then answered: last-clean written"
# a non-timeout failure keeps its own finding
alarm ".zshrc exits 7 keeps its finding (not inconclusive)" 'echo "exit 7" > "$T/home/.zshrc"' 'the probe exited 7'
grep -q inconclusive "$T/out"; chk $? 1 "exit 7: not called inconclusive"
# (b) hook.ggscan.command: each value, and where it is set
fresh; printf '[hook "ggscan"]\n\tcommand = %s/ggshield-prepush-scan\n' "$T/root" >> "$T/home/.gitconfig"; rc=$(run)
chk "$rc" 0 "the forced value plus a matching copy in a root-owned file (the real /etc/gitconfig): clean"
fresh; printf '[hook "ggscan"]\n\tcommand = /bin/true\n' >> "$T/home/.gitconfig"; rc=$(run)
chk "$rc" 1 "a matching value then a differing one: rc 1"; grep -q 'hook.ggscan.command differs' "$T/out"; chk $? 0 "a differing value among matching ones: a finding"
fresh; printf '[hook "ggscan"]\n\tcommand = /bin/true\n\tcommand = %s/ggshield-prepush-scan\n' "$T/root" >> "$T/home/.gitconfig"; rc=$(run)
chk "$rc" 1 "a differing value then a matching one: rc 1"
nosecret /bin/true
alarm "matching value in a user-owned file" 'printf "[hook \"ggscan\"]\n\tcommand = %s/ggshield-prepush-scan\n" "$T/root" >> "$T/home/.gitconfig"; UOWN=$T/home/.gitconfig' 'is set in a user-owned file .*/home/.gitconfig (value not shown)'
fresh; UOWN=$T/home/other; rc=$(run); chk "$rc" 0 "another file is the user-owned one: clean"
fresh; rc=$(cd / && GGDRIFT_USEROWNED="$T/home/.gitconfig" /usr/bin/timeout 60 sh "$SCRIPT" --print-config </dev/null 2>&1); case $rc in "test=0 "*) r=0 ;; *) r=1 ;; esac; chk $r 0 "GGDRIFT_USEROWNED without --test is ignored"
fresh; printf '[hook "ggscan"]\n\tcommand = %s/ggshield-prepush-scan\n' "$T/root" > "$T/home/inc9.inc"; printf '[include]\n\tpath = %s/home/inc9.inc\n' "$T" >> "$T/home/.gitconfig"; UOWN=$T/home/inc9.inc; rc=$(run)
chk "$rc" 1 "matching value in a user-owned included file: rc 1"; grep -q 'user-owned file .*inc9.inc' "$T/out"; chk $? 0 "included file named in the finding"
# ---- round 8 (Jeremy, 5 Dec 2026, d_01M92AS0AS5SMWCFEEJTW0ZC3K): hook.ggscan.command is forced next to core.hooksPath, set in no user-owned file
fresh; rc=$(run); chk "$rc" 0 "round 8: COUNT 2, KEY_0 core.hooksPath, KEY_1 hook.ggscan.command (launchd, zshenv and plist): clean"
chk "$(grep -c 'DRIFT' "$T/out")" 0 "round 8: the clean run reports no finding"
fresh; LCOUNT=1 L_KEY1= L_VAL1= L_KEY2= L_VAL2= L_KEY3= L_VAL3= L_KEY4= L_VAL4=; rc=$(run)
chk "$rc" 1 "round 8: launchd COUNT 1 (only core.hooksPath forced): rc 1"; grep -q "COUNT is 1, not 5" "$T/out"; chk $? 0 "round 8: launchd COUNT 1: finding says COUNT is 1, not 5"
grep -q "forces hook.ggscan.command 0 times" "$T/out"; chk $? 0 "round 8: launchd COUNT 1: the missing command key is named"
alarm "round 8: .zshenv with COUNT 1 (core.hooksPath only)" 'printf "_ggh=\"%s\"\nexport GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=%s\n" "$T/root" "$T/root" > "$T/home/.zshenv"' 'hook.ggscan.command is not forced to exactly'
alarm "round 8: launchd COUNT 3 (only three forced)" 'LCOUNT=3' "COUNT is 3, not 5"
alarm "round 8: an extra copy in ~/.gitconfig (user-owned)" 'printf "[hook \"ggscan\"]\n\tcommand = %s/ggshield-prepush-scan\n" "$T/root" >> "$T/home/.gitconfig"; UOWN=$T/home/.gitconfig' 'is set in a user-owned file .*/home/.gitconfig (value not shown)'
alarm "round 8: a copy in Homebrew's system gitconfig (user-owned)" 'printf "[hook \"ggscan\"]\n\tevent = pre-push\n\tcommand = %s/ggshield-prepush-scan\n" "$T/root" >> "$T/sys2"; UOWN=$T/sys2' 'git2: hook.ggscan.command is set in a user-owned file .*/sys2 (value not shown)'
alarm "round 8: a wrong path in launchd's VALUE_1" 'L_VAL1=/Users/x/evil-scan' 'KEY_1 is hook.ggscan.command, value is not'
grep -q 'hook.ggscan.command differs' "$T/out"; chk $? 0 "round 8: wrong VALUE_1: git reads the wrong value too (differs)"
grep -q '/Users/x/evil-scan' "$T/out" "$T/state/drift"; chk $? 1 "round 8: wrong VALUE_1: the wrong path is not printed"
alarm "round 8: a wrong path in .zshenv's VALUE_1" 'printf "_ggh=\"%s\"\nexport GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=%s GIT_CONFIG_KEY_1=hook.ggscan.command GIT_CONFIG_VALUE_1=/bin/true\n" "$T/root" "$T/root" > "$T/home/.zshenv"' 'hook.ggscan.command is not forced to exactly'
alarm "round 8: a credential in VALUE_1 is not shown" 'L_VAL1="env GG_API_KEY=FAKE_FORCED_SECRET $T/root/ggshield-prepush-scan"' 'KEY_1 is hook.ggscan.command, value is not'
nosecret FAKE_FORCED_SECRET
alarm "round 8: the plist still sets COUNT 1" 'sed -i "" "s|GIT_CONFIG_COUNT 5;|GIT_CONFIG_COUNT 1;|" "$T/home/hookspath.plist"' 'does not set GIT_CONFIG_COUNT 5'
alarm "round 8: the plist lacks KEY_1" 'sed -i "" "s|GIT_CONFIG_KEY_1 hook.ggscan.command;|GIT_CONFIG_KEY_1 core.editor;|" "$T/home/hookspath.plist"' 'does not set GIT_CONFIG_KEY_1'
alarm "round 8: the plist's VALUE_1 names another path" 'sed -i "" "s|GIT_CONFIG_VALUE_1 \"[^\"]*\"|GIT_CONFIG_VALUE_1 \"/bin/true\"|" "$T/home/hookspath.plist"' 'does not set GIT_CONFIG_VALUE_1'
alarm "round 8: KEY_1 forced but not hook.ggscan.command (launchd)" 'L_KEY1=core.editor L_VAL1=vim' 'KEY_1 is core.…editor, value not shown'
# round 3 (5 Dec 2026): this row said "clean" in round 8, when the order of the two forced keys did not matter. The forced values are now compared in launchd's order
# (security's ask 2), so the swapped order is drift: the zsh probes say the entries are not exactly the five, in that order.
alarm "round 3: the two forced keys in the other order (was clean in round 8, now drift: launchd's order is the rule)" 'L_KEY0=hook.ggscan.command L_VAL0=$T/root/ggshield-prepush-scan L_KEY1=core.hooksPath L_VAL1=$T/root; zshenv hook.ggscan.command "$T/root/ggshield-prepush-scan" "export GIT_CONFIG_KEY_1=core.hooksPath GIT_CONFIG_VALUE_1=$T/root"' 'not exactly the five forced entries'
# ---- round 9 (5 Dec 2026, security's round-1 blocker): the event, enabled and hook.pre-push.enabled are forced too, so no file can switch the scan off
fresh; rc=$(run); chk "$rc" 0 "round 9: five forced keys (launchd, zshenv, plist) and a hostile repo: clean"
chk "$(grep -c DRIFT "$T/out")" 0 "round 9: the clean run reports no finding"
ls "$T/state" | grep -q '^hostile\.'; chk $? 1 "round 9: the hostile scratch repo is removed at exit"
alarm "round 9: launchd COUNT 2 (the round-1 shape: command only)" 'LCOUNT=2' "COUNT is 2, not 5"
grep -q 'forces hook.ggscan.event 0 times' "$T/out"; chk $? 0 "round 9: COUNT 2: the missing event key is named"
grep -q 'forces hook.ggscan.enabled 0 times' "$T/out"; chk $? 0 "round 9: COUNT 2: the missing enabled key is named"
grep -q 'forces hook.pre-push.enabled 0 times' "$T/out"; chk $? 0 "round 9: COUNT 2: the missing hook.pre-push.enabled key is named"
grep -q 'sets hostile values, hook.ggscan.enabled does not resolve to the forced value' "$T/out"; chk $? 0 "round 9: COUNT 2: a hostile repo's enabled=false is NOT outvoted, the finding says so"
grep -q 'sets hostile values (enabled=false, empty event), git hook list pre-push does not list ggscan' "$T/out"; chk $? 0 "round 9: COUNT 2: a hostile repo really switches the scan off (git hook list loses ggscan)"
alarm "round 9: launchd hook.ggscan.event is something else" 'L_VAL2=push' 'KEY_2 is hook.ggscan.event, value is not pre-push'
alarm "round 9: launchd hook.ggscan.enabled is false" 'L_VAL3=false' 'KEY_3 is hook.ggscan.enabled, value is not true'
alarm "round 9: launchd hook.pre-push.enabled is false" 'L_VAL4=false' 'KEY_4 is hook.pre-push.enabled, value is not true'
alarm "round 9: launchd forces hook.ggscan.enabled twice (KEY_4 repeats it)" 'L_KEY4=hook.ggscan.enabled' 'forces hook.ggscan.enabled 2 times'
alarm "round 9: .zshenv forces no event key" 'printf "_ggh=\"%s\"\nexport GIT_CONFIG_COUNT=4 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=%s GIT_CONFIG_KEY_1=hook.ggscan.command GIT_CONFIG_VALUE_1=%s/ggshield-prepush-scan GIT_CONFIG_KEY_2=hook.ggscan.enabled GIT_CONFIG_VALUE_2=true GIT_CONFIG_KEY_3=hook.pre-push.enabled GIT_CONFIG_VALUE_3=true\n" "$T/root" "$T/root" "$T/root" > "$T/home/.zshenv"' 'hook.ggscan.event is not forced to exactly pre-push'
alarm "round 9: .zshenv forces enabled=false" 'zshenv core.hooksPath "$T/root"; sed -i "" "s|GIT_CONFIG_VALUE_3=true|GIT_CONFIG_VALUE_3=false|" "$T/home/.zshenv"' 'hook.ggscan.enabled is not forced to exactly true'
alarm "round 9: .zshenv forces hook.pre-push.enabled=false" 'zshenv core.hooksPath "$T/root"; sed -i "" "s|GIT_CONFIG_VALUE_4=true|GIT_CONFIG_VALUE_4=false|" "$T/home/.zshenv"' 'hook.pre-push.enabled is not forced to exactly true'
alarm "round 9: the plist lacks the event pair" 'sed -i "" "s|GIT_CONFIG_KEY_2 hook.ggscan.event;|GIT_CONFIG_KEY_2 core.editor;|" "$T/home/hookspath.plist"' 'does not set GIT_CONFIG_KEY_2/VALUE_2'
alarm "round 9: the plist lacks the enabled pair" 'sed -i "" "s|GIT_CONFIG_VALUE_3 true|GIT_CONFIG_VALUE_3 false|" "$T/home/hookspath.plist"' 'does not set GIT_CONFIG_KEY_3/VALUE_3'
alarm "round 9: the plist lacks the hook.pre-push.enabled pair" 'sed -i "" "s|GIT_CONFIG_KEY_4 hook.pre-push.enabled|GIT_CONFIG_KEY_4 core.editor|" "$T/home/hookspath.plist"' 'does not set GIT_CONFIG_KEY_4/VALUE_4'
# the effective values read from a repo whose own .git/config is hostile: the forced values win. (The check builds that repo itself; this row
# builds one by hand and asks git the same question, so the check's premise is measured here, with the same gits the check uses.)
fresh; H=$T/hostile-by-hand; mkdir -p "$H"; (cd "$H" && /usr/bin/git init -q --template= . </dev/null)
printf '[core]\n\thooksPath = /nonexistent-hostile\n[hook "ggscan"]\n\tenabled = false\n\tevent =\n\tcommand = /usr/bin/false\n[hook "pre-push"]\n\tenabled = false\n' >> "$H/.git/config"
FE="GIT_CONFIG_COUNT=5 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=$T/root GIT_CONFIG_KEY_1=hook.ggscan.command GIT_CONFIG_VALUE_1=$T/root/ggshield-prepush-scan GIT_CONFIG_KEY_2=hook.ggscan.event GIT_CONFIG_VALUE_2=pre-push GIT_CONFIG_KEY_3=hook.ggscan.enabled GIT_CONFIG_VALUE_3=true GIT_CONFIG_KEY_4=hook.pre-push.enabled GIT_CONFIG_VALUE_4=true"
for g in /usr/bin/git /opt/homebrew/bin/git; do
    [ -x "$g" ] || continue
    (cd "$H" && env -i HOME="$T/home" $FE "$g" hook list pre-push 2>&1) | grep -Fxq ggscan; chk $? 0 "round 9: $g in a hostile repo with the forced values: hook list has the plain line ggscan"
    (cd "$H" && env -i HOME="$T/home" "$g" hook list pre-push 2>&1) | grep -Fxq ggscan; chk $? 1 "round 9: $g in the same repo WITHOUT the forced values: no plain ggscan line (the hostile file does switch it off, so the forced values are what stops it)"
    for kv in "hook.ggscan.enabled true" "hook.ggscan.event pre-push" "hook.pre-push.enabled true" "hook.ggscan.command $T/root/ggshield-prepush-scan" "core.hooksPath $T/root"; do
        chk "$(cd "$H" && env -i HOME="$T/home" $FE "$g" config --get "${kv% *}")" "${kv#* }" "round 9: $g hostile repo, forced: ${kv% *} is the forced value"
    done
done
# ---- round 3: the root pin (5 Dec 2026, security). The pin and this script sit in the root folder; the script checks itself against the pin first.
refused() { # NAME, setup command, expected text: rc 3, REFUSED, the text, ONE alert, no drift marker, no other check ran
    fresh; eval "$2"; rc=$(run)
    chk "$rc" 3 "$1: rc 3"
    grep -q 'REFUSED to run' "$T/out"; chk $? 0 "$1: says REFUSED"
    grep -q "$3" "$T/out"; chk $? 0 "$1: names it ($3)"
    chk "$(posts)" 1 "$1: one alert"
    [ ! -f "$T/state/drift" ]; chk $? 0 "$1: no drift marker (nothing else was checked)"
    run >/dev/null; chk "$(posts)" 1 "$1: refused twice, alerted once"
}
fresh; rc=$(run); chk "$rc" 0 "round 3: the script under test is the one the pin names (sha $(shasum -a 256 < "$SCRIPT" | cut -c1-12)): clean"
if [ -z "${DRIFT_SCRIPT:-}" ]; then
refused "round 3: a changed copy of the script" 'cp "$SCRIPT" "$T/changed.sh"; echo "# x" >> "$T/changed.sh"; SCRIPT_KEEP=$SCRIPT; SCRIPT=$T/changed.sh' "this script's sha-256 is"
SCRIPT=${DRIFT_SCRIPT:-$SRC/files/ggshield-hooks-drift.sh}
fi
refused "round 3: the pin has no line for the script" 'grep -v " ggshield-hooks-drift.sh$" "$HERE/pinned-manifest" > "$T/pin3"; MAN=$T/pin3' 'the pin has no line for ggshield-hooks-drift.sh'
refused "round 3: the pin names another hash for the script" 'sed "s/^f [0-9a-f]* \(.\) ggshield-hooks-drift.sh$/f 0000000000000000000000000000000000000000000000000000000000000000 \1 ggshield-hooks-drift.sh/" "$HERE/pinned-manifest" > "$T/pin3"; MAN=$T/pin3' 'the root-owned pin says 0000'
refused "round 3: the pin lists the script twice" 'cp "$HERE/pinned-manifest" "$T/pin3"; grep " ggshield-hooks-drift.sh$" "$HERE/pinned-manifest" >> "$T/pin3"; MAN=$T/pin3' 'more than one line'
refused "round 3: the pin is group-writable" 'cp "$HERE/pinned-manifest" "$T/pin3"; chmod 664 "$T/pin3"; MAN=$T/pin3' 'group- or other-writable'
refused "round 3: the pin is a symlink" 'ln -s "$HERE/pinned-manifest" "$T/pin3"; MAN=$T/pin3' 'no pin file'
refused "round 3: the pin has an ACL entry" 'cp "$HERE/pinned-manifest" "$T/pin3"; chmod +a "everyone deny delete" "$T/pin3"; MAN=$T/pin3' 'has an ACL entry'
# the pin file inside the folder: allowed by name, held to 0644 and a plain file
fresh; cp "$HERE/pinned-manifest" "$T/root/ggshield-pinned-manifest"; chmod 644 "$T/root/ggshield-pinned-manifest"; rc=$(run); chk "$rc" 0 "round 3: ggshield-pinned-manifest 0644 in the folder: clean (not an extra entry)"
alarm "round 3: the pin file in the folder is group-writable" 'cp "$HERE/pinned-manifest" "$T/root/ggshield-pinned-manifest"; chmod 664 "$T/root/ggshield-pinned-manifest"' 'ggshield-pinned-manifest'
alarm "round 3: the pin file in the folder is a symlink" 'ln -s "$HERE/pinned-manifest" "$T/root/ggshield-pinned-manifest"' 'ggshield-pinned-manifest: not a regular file'
alarm "round 3: another extra file next to the pin file" 'cp "$HERE/pinned-manifest" "$T/root/ggshield-pinned-manifest"; chmod 644 "$T/root/ggshield-pinned-manifest"; echo x > "$T/root/ggshield-pinned-manifest.old"' 'ggshield-pinned-manifest.old: not in the pin'
alarm "round 3: the root copy of the script is tampered (the folder check sees it too)" 'echo "# x" >> "$T/root/ggshield-hooks-drift.sh"' 'ggshield-hooks-drift.sh: sha-256'
alarm "round 3: the root copy of the script lost its exec bit" 'chmod 644 "$T/root/ggshield-hooks-drift.sh"' 'ggshield-hooks-drift.sh: mode is 644, pinned 755'
# ---- round 3: the scrubbed-launcher row (a zsh that gets GIT_CONFIG_COUNT and VALUE_0..4 but no KEY_*)
zshenv_norepair() { # the shape of the 5 Dec incident: forces the five pairs only when no COUNT is set, so a launcher-scrubbed start is left without KEYs
    printf '_ggh="%s"
if [ -z "${GIT_CONFIG_COUNT-}" ]; then export GIT_CONFIG_COUNT=5 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=%s GIT_CONFIG_KEY_1=hook.ggscan.command GIT_CONFIG_VALUE_1=%s/ggshield-prepush-scan GIT_CONFIG_KEY_2=hook.ggscan.event GIT_CONFIG_VALUE_2=pre-push GIT_CONFIG_KEY_3=hook.ggscan.enabled GIT_CONFIG_VALUE_3=true GIT_CONFIG_KEY_4=hook.pre-push.enabled GIT_CONFIG_VALUE_4=true; fi
' "$T/root" "$T/root" "$T/root" > "$T/home/.zshenv"
}
zshenv_count6() { # repairs the five keys, then appends a sixth entry only in a scrubbed start (COUNT 6)
    { printf '_ggs=${GIT_CONFIG_KEY_0+set}
'; cat "$T/home/.zshenv"; printf '[ -z "$_ggs" ] && export GIT_CONFIG_COUNT=6 GIT_CONFIG_KEY_5=core.editor GIT_CONFIG_VALUE_5=vim
'; } > "$T/home/.zshenv.n" && mv -f "$T/home/.zshenv.n" "$T/home/.zshenv"
}
fresh; rc=$(run); chk "$rc" 0 "round 3: scrubbed-launcher probe, fixture .zshenv exports all keys: clean"
alarm "round 3: .zshenv that does not repair scrubbed KEYs" 'zshenv_norepair' 'zsh scrubbed-launcher -c'
grep -q 'zsh -c (reads' "$T/out"; chk $? 1 "round 3: ... only the scrubbed-launcher probe says so (the clean-start probe is clean)"
grep -q 'git does not work there' "$T/out"; chk $? 0 "round 3: ... git itself fails there (missing config key), and the finding says so"
alarm "round 3: .zshenv that turns the scrubbed environment into COUNT 6" 'zshenv core.hooksPath "$T/root"; zshenv_count6' 'zsh scrubbed-launcher -c (reads'
grep -q 'not exactly the five forced entries' "$T/out"; chk $? 0 "round 3: ... the finding says the entries are not exactly the five"
# ---- round 6 review (security, 2 Dec), checked again 5 Dec 2026
# 1. an include path holding a newline would be split into two paths and escape the walk: a finding of its own
alarm "includeIf path holding a newline" 'printf "[includeIf \"gitdir:/nonexistent/\"]\n\tpath = a\\\\nb\n" >> "$T/home/.gitconfig"' 'holds a newline'
alarm "include path with a newline whose second line is a real file that disables the hook" 'printf "[hook \"ggscan\"]\n\tenabled = false\n" > "$T/home/inc9.inc"; printf "[includeIf \"gitdir:/nonexistent/\"]\n\tpath = x\\\\n%s/home/inc9.inc\n" "$T" >> "$T/home/.gitconfig"' 'holds a newline'
fresh; printf '[includeIf "gitdir:/nonexistent/"]\n\tpath = %s/home/ok.inc\n' "$T" >> "$T/home/.gitconfig"; : > "$T/home/ok.inc"; rc=$(run); chk "$rc" 0 "an ordinary include path (no newline): clean"
# 2. abbreviated and quoted options in an alias
alarm "alias with an abbreviated --no-veri" 'ali "zzab = push --no-veri"' 'alias alias.…zzab'
alarm "alias whose option follows a carriage return (git splits there)" 'ali "$(printf "zzcr = push\\r--no-verify")"' 'alias alias.…zzcr'
alarm "alias with a quoted --no-verify" 'ali "zzqv = push \\\"--no-verify\\\""' 'alias alias.…zzqv'
alarm "alias with a quoted -c" 'ali "zzqc = \\\"-c\\\" include.path=/x push"' 'alias alias.…zzqc'
alarm "alias with a backslash inside --no-verify" 'ali "zzbs = push --no-ver\\\\ify"' 'alias alias.…zzbs'
# 3. a start-up file's background child must not hang the probe: the check still ends with a verdict, well before the child does
fresh; echo 'nohup sleep 45 &' > "$T/home/.zshrc"; t0=$(date +%s); rc=$(run); t1=$(date +%s)
chk "$rc" 0 "a .zshrc that leaves a background child (nohup sleep 45 &): the check ends with a verdict (clean)"
[ $((t1 - t0)) -lt 40 ]; chk $? 0 "... and does not wait for the child ($((t1 - t0)) s, the child sleeps 45)"
# ---- round 29 (10 Dec 2026, security's blocker on round 27): Homebrew's system config holds `[include] path = /etc/gitconfig` and no hook key; /etc/gitconfig (root-owned) holds the event and the command.
# $T/etc-gitconfig stands in for it (GGDRIFT_ETCGC, test mode only). Only that exact path, and only while root-owned, may hold them; every other include keeps the strict check.
etcblock() { printf '[hook "ggscan"]\n\tevent = pre-push\n\tcommand = %s/ggshield-prepush-scan\n' "$T/root"; }
fresh; etcblock > "$T/etc-gitconfig"; printf '[include]\n\tpath = %s/etc-gitconfig\n' "$T" > "$T/sys2"; rc=$(run)
chk "$rc" 0 "round 29: Homebrew's system config only includes the root-owned /etc/gitconfig (event and command there): clean"
chk "$(grep -c 'DRIFT' "$T/out")" 0 "round 29: ... and no finding is reported"
alarm "round 29: the same block in an include of ANY OTHER file" 'etcblock > "$T/home/other-etc"; printf "[include]\n\tpath = %s/home/other-etc\n" "$T" > "$T/sys2"' 'git2: the included file .*other-etc sets hook.ggscan'
alarm "round 29: the included /etc/gitconfig is user-owned" 'etcblock > "$T/etc-gitconfig"; printf "[include]\n\tpath = %s/etc-gitconfig\n" "$T" > "$T/sys2"; UOWN=$T/etc-gitconfig' 'git2: the included file .*etc-gitconfig sets hook.ggscan'
alarm "round 29: the included /etc/gitconfig also disables the hook" 'etcblock > "$T/etc-gitconfig"; printf "\tenabled = false\n" >> "$T/etc-gitconfig"; printf "[include]\n\tpath = %s/etc-gitconfig\n" "$T" > "$T/sys2"' 'git2: the root-owned included file .*etc-gitconfig sets hook.ggscan.\* other than the event and the command'
alarm "round 29: the included /etc/gitconfig sets core.hooksPath" 'etcblock > "$T/etc-gitconfig"; printf "[core]\n\thooksPath = /evil\n" >> "$T/etc-gitconfig"; printf "[include]\n\tpath = %s/etc-gitconfig\n" "$T" > "$T/sys2"' 'git2: the root-owned included file .*etc-gitconfig sets hook.ggscan.\* other than the event and the command, or core.hooksPath'
alarm "round 29: the include of /etc/gitconfig is missing its file" 'rm -f "$T/etc-gitconfig"' 'etc-gitconfig is missing or unreadable'
# ---- round 30 (10 Dec 2026, security's FIX_THEN_SHIP on round 29)
# Fix 1: with no forced environment and no home, EACH listed git reads hook.ggscan.event and .command exactly once, from the root-owned /etc/gitconfig
NOENV='with no forced environment and no home, hook.ggscan.'
alarm "round 30: Homebrew-type git whose system config has no include of /etc/gitconfig" ': > "$T/sys2"' "git2: ${NOENV}event does not come exactly once"
alarm "round 30: ... the same git, the command" ': > "$T/sys2"' "git2: ${NOENV}command does not come exactly once"
alarm "round 30: the first git loses its include too" ': > "$T/sys1"' "git1: ${NOENV}event does not come exactly once"
alarm "round 30: /etc/gitconfig with no block (the included file holds no key)" 'printf "[credential]\n\thelper = osxkeychain\n" > "$T/etc-gitconfig"' 'git2: the included file .*etc-gitconfig holds neither hook.ggscan.event nor hook.ggscan.command'
alarm "round 30: ... and each git reads no event from it" 'printf "[credential]\n\thelper = osxkeychain\n" > "$T/etc-gitconfig"' "git1: ${NOENV}event does not come exactly once"
alarm "round 30: /etc/gitconfig with the event but no command" 'printf "[hook \"ggscan\"]\n\tevent = pre-push\n" > "$T/etc-gitconfig"' "git2: ${NOENV}command does not come exactly once"
alarm "round 30: /etc/gitconfig with the block twice" 'etcblock >> "$T/etc-gitconfig"' "git2: ${NOENV}event does not come exactly once"
alarm "round 30: /etc/gitconfig whose event is not pre-push" 'sed -i "" "s/event = pre-push/event = pre-commit/" "$T/etc-gitconfig"' "git2: ${NOENV}event does not come exactly once"
alarm "round 30: the git's system config names /etc/gitconfig, user-owned" 'UOWN=$T/etc-gitconfig' "git2: ${NOENV}event does not come exactly once"
fresh; rc=$(run); chk "$rc" 0 "round 30: the baseline (both gits include the root-owned /etc/gitconfig stand-in): clean"
# Fix 2: a switch-off key in a file git reads (global, system, included) is a finding; the forced environment outvotes it, but the file is flagged
alarm "round 30: hook.pre-push.enabled=false in the global ~/.gitconfig" 'printf "[hook \"pre-push\"]\n\tenabled = false\n" >> "$T/home/.gitconfig"' 'hook.pre-push.\* key'
alarm "round 30: hook.pre-push.enabled=false in the second git's system config" 'printf "[hook \"pre-push\"]\n\tenabled = false\n" >> "$T/sys2"' 'git2: .*sys2 sets a hook.pre-push.\* key'
alarm "round 30: any other hook.pre-push.* key (here .command) in the global file" 'printf "[hook \"pre-push\"]\n\tcommand = /bin/true\n" >> "$T/home/.gitconfig"' 'hook.pre-push.\* key'
alarm "round 30: hook.pre-push.enabled=false in the root-owned /etc/gitconfig itself" 'printf "[hook \"pre-push\"]\n\tenabled = false\n" >> "$T/etc-gitconfig"' 'etc-gitconfig sets a hook.pre-push.\* key'
alarm "round 30: hook.ggscan.enabled=false in the global ~/.gitconfig" 'printf "[hook \"ggscan\"]\n\tenabled = false\n" >> "$T/home/.gitconfig"' 'sets hook.ggscan.enabled to false'
alarm "round 30: hook.ggscan.enabled=no (git reads it as false)" 'printf "[hook \"ggscan\"]\n\tenabled = no\n" >> "$T/home/.gitconfig"' 'sets hook.ggscan.enabled to false'
alarm "round 30: hook.ggscan.enabled=maybe (not a boolean)" 'printf "[hook \"ggscan\"]\n\tenabled = maybe\n" >> "$T/home/.gitconfig"' 'hook.ggscan.enabled to something git cannot read'
fresh; printf '[hook "ggscan"]\n\tenabled = true\n' >> "$T/home/.gitconfig"; rc=$(run); chk "$rc" 0 "round 30: hook.ggscan.enabled=true in the global file: clean"
# ---- round 25b: the user-owned NUL-file exceptions file ~/.config/ggshield-hooks/nul-exceptions
nxf() { mkdir -p "$T/home/.config/ggshield-hooks"; printf '%s\n' "$@" > "$T/home/.config/ggshield-hooks/nul-exceptions"; chmod 600 "$T/home/.config/ggshield-hooks/nul-exceptions"; }
NXP=$T/home/.config/ggshield-hooks/nul-exceptions
fresh; rc=$(run); chk "$rc" 0 "r25b: no exceptions file, never seen: clean"
alarm "r25b: the exceptions file appears" 'nxf "secret/path.env $(printf 0%.0s $(seq 64))"' 'NUL-file exceptions file .*appeared: 1 line(s), sha-256 [0-9a-f]\{64\} (paths not shown)'
! grep -q 'secret/path.env' "$T/out"; chk $? 0 "r25b: appear finding does not print the path held in the file"
rc=$(run); chk "$rc" 0 "r25b: the next run, nothing changed: clean again"
fresh; nxf "a.env $(printf 1%.0s $(seq 64))"; rc=$(run); chk "$rc" 1 "r25b: file present at first sight: reported once"
rc=$(run); chk "$rc" 0 "r25b: ... and not reported again while it stays the same"
nxf "a.env $(printf 1%.0s $(seq 64))" "b.env $(printf 2%.0s $(seq 64))"; rc=$(run); chk "$rc" 1 "r25b: a line added: rc 1"
grep -q 'exceptions file .*changed: 1 -> 2 line(s), sha-256 [0-9a-f]\{64\} -> [0-9a-f]\{64\}' "$T/out"; chk $? 0 "r25b: names the line counts and both sha-256, not the paths"
! grep -q 'b.env' "$T/out"; chk $? 0 "r25b: change finding does not print the paths"
rm -f "$NXP"; rc=$(run); chk "$rc" 1 "r25b: the file disappears: rc 1"
grep -q 'exceptions file .*disappeared (it held 2 line(s))' "$T/out"; chk $? 0 "r25b: says it disappeared"
rc=$(run); chk "$rc" 0 "r25b: after the disappearance was reported: clean"
alarm "r25b: group-writable" 'nxf "a.env $(printf 1%.0s $(seq 64))"; chmod 660 "$NXP"' 'nul-exceptions is group- or other-writable'
rc=$(run); chk "$rc" 1 "r25b: group-writable is reported on every run, not once"
alarm "r25b: a symbolic link" 'mkdir -p "$T/home/.config/ggshield-hooks"; printf "x\n" > "$T/elsewhere"; ln -s "$T/elsewhere" "$NXP"' 'nul-exceptions is a symbolic link'
alarm "r25b: not a regular file" 'mkdir -p "$NXP"' 'nul-exceptions is not a regular file'
echo "== $ok PASS, $bad FAIL"; [ "$bad" -eq 0 ]
