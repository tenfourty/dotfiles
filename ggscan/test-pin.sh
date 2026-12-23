#!/bin/bash
# test-pin.sh -- round 2 (5 Dec 2026, security finding 3): the scan finds ggshield and python3 in fixed folders, never on the caller's PATH.
#   bash test-pin.sh [WORKDIR]     WORKDIR must not exist yet. No root; nothing live is touched; the real ggshield is never started.
# Rows: PIN1  an attacker's ggshield and python3 first on PATH are never run (a pushed ref is a deletion, so no scan is needed, but the remote listing
#             still runs through python3); PIN2 the folders are the only place looked in: a ggshield that exists only on PATH refuses the push;
#             PIN3 a relative folder in the TEST COPY's folder line is ignored; PIN4 python3 missing from the folders refuses the push; PIN5 in the test
#             copy the stub in its folder IS used, though an attacker's ggshield is first on PATH (the suites' own mechanism works).
#             Round 3 (6 Dec 2026, security's ruling): the installed scan has NO override. PIN2-PIN5 run a TEST COPY (render-test-scan.sh) whose one
#             folder line is rewritten; PIN7 shows an exported GGSHIELD_TOOL_DIRS (naming an attacker's folder) changes nothing in the INSTALLED scan.
#             PIN6 the installed code has no `command -v ggshield|python3` and no bare `ggshield`/`python3` word left that starts a process.
SRC=$(cd "$(dirname "$0")" && pwd -P)
W=${1:?WORKDIR (must not exist yet)}
[ ! -e "$W" ] || { echo "$W exists; give a new folder" >&2; exit 2; }
mkdir -p "$W" || exit 2
pass=0; fail=0
ok() { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
SCAN=$SRC/files/ggshield-prepush-scan
. "$SRC/render-test-scan.sh"
tcopy() { # NAME TOOLDIRS : a test copy of the hook folder with the scan's folder line rewritten; sets SCANF to its scan
    render_hooks_copy "$SRC/files" "$W/hk-$1" "$2" || exit 2; SCANF=$W/hk-$1/ggshield-prepush-scan; }
SCANF=$SCAN
GITPATH=/opt/homebrew/bin:/usr/bin:/bin
# attacker folder: both tools log and exit 0
A=$W/attacker; mkdir -p "$A"
for t in ggshield python3; do printf '#!/bin/sh\necho "%s $*" >> "%s/ran"\nexit 0\n' "$t" "$W" > "$A/$t"; chmod 755 "$A/$t"; done
# a remote and a repository whose push deletes a branch
# Set-up commits read no machine git config: since round 33 the installed commit-time scan would run on them (and refuse, with no vault here).
# The remote is made by a bare clone, never by a push: on a Mac with the scan installed, a set-up push would run the real hook (9 Dec 2026).
git init -q -b main "$W/repo" && ( cd "$W/repo" && GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null git -c user.name=t -c user.email=t@t commit -q --allow-empty -m one ) && git clone -q --bare "$W/repo" "$W/remote.git" && ( cd "$W/repo" && git remote add origin "$W/remote.git" && git fetch -q origin ) || exit 2
Z=0000000000000000000000000000000000000000
LINE="(delete) $Z refs/heads/main $(git -C "$W/repo" rev-parse HEAD)"
scan() { # NAME [VAR=VAL...] : the scan with PATH = attacker folder first; output in $W/NAME.out, rc in RC
    n=$1; shift
    ( cd "$W/repo" && printf '%s\n' "$LINE" | env -i PATH="$A:$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 "$@" sh "$SCANF" origin "$W/remote.git" ) > "$W/$n.out" 2>&1 </dev/null
    RC=$?; }
ran() { [ -s "$W/ran" ]; }
# PIN1: no override (the installed behaviour). The real ggshield and python3 of this Mac are used if present; the attacker's are not.
rm -f "$W/ran"; scan PIN1; echo "$RC" > "$W/PIN1.rc"
if ! ran && { { [ "$RC" -eq 0 ] && grep -q 'is deleted, nothing to scan' "$W/PIN1.out"; } || { [ "$RC" -eq 1 ] && grep -q 'push is refused' "$W/PIN1.out"; }; }; then ok "PIN1 an attacker's ggshield and python3 first on PATH are not run (rc=$RC: $(tr '\n' ' ' < "$W/PIN1.out" | cut -c1-90))"
else bad "PIN1 attacker tool ran or the scan did not finish as expected (rc=$RC ran=$(ran && echo yes || echo no): $(tr '\n' ' ' < "$W/PIN1.out" | cut -c1-140))"; fi
# PIN2: the folders hold python3 but no ggshield (/usr/bin), the attacker's ggshield is on PATH: refused
rm -f "$W/ran"; tcopy PIN2 /usr/bin; scan PIN2
if ! ran && [ "$RC" -eq 1 ] && grep -q 'ggshield: not found in /usr/local/bin' "$W/PIN2.out"; then ok "PIN2 ggshield only on PATH (not in the folders): push refused, attacker not run"
else bad "PIN2 (rc=$RC ran=$(ran && echo yes || echo no): $(tr '\n' ' ' < "$W/PIN2.out" | cut -c1-140))"; fi
# PIN3: a relative folder in the test copy is ignored (the attacker's folder named relatively still does not count)
rm -f "$W/ran"; ( cd "$W" && mkdir -p rel && cp "$A/ggshield" "$A/python3" rel/ ) ; tcopy PIN3 rel; scan PIN3
if [ "$RC" -eq 1 ] && grep -q 'not found in /usr/local/bin' "$W/PIN3.out"; then ok "PIN3 a relative folder in the test copy is ignored: push refused"
else bad "PIN3 (rc=$RC: $(tr '\n' ' ' < "$W/PIN3.out" | cut -c1-140))"; fi
# PIN4: a folder with ggshield but no python3
mkdir -p "$W/gg-only"; cp "$A/ggshield" "$W/gg-only/ggshield"
rm -f "$W/ran"; tcopy PIN4 "$W/gg-only"; scan PIN4
if ! ran && [ "$RC" -eq 1 ] && grep -q 'python3 not found in /usr/local/bin, so' "$W/PIN4.out"; then ok "PIN4 python3 missing from the folders: push refused, nothing ran"
else bad "PIN4 (rc=$RC ran=$(ran && echo yes || echo no): $(tr '\n' ' ' < "$W/PIN4.out" | cut -c1-140))"; fi
# PIN5: the test copy names a folder with working tools (a copy of this Mac's python3 is not needed: /usr/bin has one); the attacker is still first on PATH
mkdir -p "$W/good"; printf '#!/bin/sh\necho "good-ggshield $*" >> "%s/good-ran"\nexit 0\n' "$W" > "$W/good/ggshield"; chmod 755 "$W/good/ggshield"
rm -f "$W/ran" "$W/good-ran"; tcopy PIN5 "$W/good:/usr/bin"; scan PIN5
if ! ran && [ "$RC" -eq 0 ] && grep -q 'is deleted, nothing to scan' "$W/PIN5.out"; then ok "PIN5 in the test copy the scan runs from the named folders and the attacker's PATH entry is not run"
else bad "PIN5 (rc=$RC ran=$(ran && echo yes || echo no): $(tr '\n' ' ' < "$W/PIN5.out" | cut -c1-140))"; fi
# PIN6: no PATH lookup of the two tools is left in the code
if ! grep -v '^[[:space:]]*#' "$SCAN" | grep -Eq 'command -v (ggshield|python3)|(^|[^$_[:alnum:]/"-])python3 -I|-- ggshield '; then ok "PIN6 the scan has no PATH lookup of ggshield or python3 left"
else bad "PIN6 a PATH lookup is left: $(grep -v '^[[:space:]]*#' "$SCAN" | grep -En 'command -v (ggshield|python3)|python3 -I|-- ggshield ' | head -3)"; fi
# PIN7 (round 3, security's ruling): an exported GGSHIELD_TOOL_DIRS has NO effect on the installed scan. It names the attacker's folder (ggshield and python3
# that log and exit 0); the scan under test is the installed file itself, not a test copy. Same result as PIN1 (no override), and nothing of the attacker's ran.
SCANF=$SCAN; rm -f "$W/ran"; scan PIN7 GGSHIELD_TOOL_DIRS="$A:/usr/bin"; rc7=$RC
if ! ran && [ "$rc7" -eq "$(cat "$W/PIN1.rc")" ] && cmp -s "$W/PIN1.out" "$W/PIN7.out"; then ok "PIN7 an exported GGSHIELD_TOOL_DIRS naming an attacker's folder has no effect on the installed scan (rc=$rc7, same output as PIN1, nothing ran)"
else bad "PIN7 the installed scan honoured GGSHIELD_TOOL_DIRS (rc=$rc7 ran=$(ran && echo yes || echo no): $(tr '\n' ' ' < "$W/PIN7.out" | cut -c1-140))"; fi
# ---- round 4 (6 Dec 2026, security's read of round 3)
# PIN8 (B1): /usr/bin/python3 is the Xcode shim and DEVELOPER_DIR, SDKROOT and TOOLCHAINS steer which python3 it starts (a faked Developer folder is not
# accepted by this Mac's shim, so the row looks at what the interpreter RECEIVES instead). The test copy names a python3 folder whose python3 records those
# three variables and then runs the real /usr/bin/python3; the scan must have unset them before it started any interpreter.
mkdir -p "$W/pyrec"; printf '#!/bin/sh\necho "py DEVELOPER_DIR=${DEVELOPER_DIR-unset} SDKROOT=${SDKROOT-unset} TOOLCHAINS=${TOOLCHAINS-unset}" >> "%s/py.env"\nexec /usr/bin/python3 "$@"\n' "$W" > "$W/pyrec/python3"; chmod 755 "$W/pyrec/python3"
rm -f "$W/ran" "$W/py.env"; tcopy PIN8 "$W/good:$W/pyrec"; scan PIN8 DEVELOPER_DIR="$W/xc" SDKROOT="$W/xc" TOOLCHAINS=com.attacker
if [ -s "$W/py.env" ] && ! grep -v 'DEVELOPER_DIR=unset SDKROOT=unset TOOLCHAINS=unset' "$W/py.env" | grep -q . && [ "$RC" -eq 0 ]; then ok "PIN8 the interpreter starts with DEVELOPER_DIR, SDKROOT and TOOLCHAINS of the pusher unset ($(wc -l < "$W/py.env" | tr -d ' ') start(s) recorded)"
else bad "PIN8 (rc=$RC; interpreter saw: $(tr '\n' ' ' < "$W/py.env" 2>/dev/null | cut -c1-200) / $(tr '\n' ' ' < "$W/PIN8.out" | cut -c1-100))"; fi
# PIN9: the installed scan looks python3 up in /usr/local/bin only, and a missing python3 refuses (PIN4 shows the refusal; here the installed text)
if grep -q '^_ggshield_gg=.*_ggshield_find python3 /usr/local/bin); _ggshield_test_env=$' "$SCAN" && ! grep -v '^[[:space:]]*#' "$SCAN" | grep -q '/usr/bin/python3\|python3 /usr/local/bin:/usr/bin'; then ok "PIN9 the installed scan's python3 folder list is /usr/local/bin only, with no /usr/bin"
else bad "PIN9 the installed scan still names /usr/bin for python3"; fi
# PIN10 (B2, and PIN7 where ggshield actually starts): a pushed commit makes the scan run the judge and so ggshield; the stub records its environment.
# The caller's PYTHONPATH, PYTHONHOME, HTTPS_PROXY, REQUESTS_CA_BUNDLE, SSL_CERT_FILE, GGSHIELD_TOOL_DIRS and DEVELOPER_DIR must not be in it; HOME must.
mkdir -p "$W/envgg"; printf '#!/bin/sh\nenv > "%s/gg.env"\nexit 0\n' "$W" > "$W/envgg/ggshield"; chmod 755 "$W/envgg/ggshield"
git -C "$W/repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m two || exit 2
LINE2="refs/heads/main $(git -C "$W/repo" rev-parse HEAD) refs/heads/main $(git -C "$W/repo" rev-parse HEAD~1)"
tcopy PIN10 "$W/envgg:/usr/bin"; rm -f "$W/gg.env"
( cd "$W/repo" && printf '%s\n' "$LINE2" | env -i PATH="$A:$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 \
    PYTHONPATH="$W/evil" PYTHONHOME="$W/evil" HTTPS_PROXY=http://127.0.0.1:9 REQUESTS_CA_BUNDLE="$W/evil/ca" SSL_CERT_FILE="$W/evil/ca" GGSHIELD_TOOL_DIRS="$A" DEVELOPER_DIR=/Library/Developer/CommandLineTools \
    sh "$SCANF" origin "$W/remote.git" ) > "$W/PIN10.out" 2>&1 </dev/null
if [ -s "$W/gg.env" ] && grep -q '^HOME=' "$W/gg.env" && ! grep -Eq '^(PYTHONPATH|PYTHONHOME|HTTPS_PROXY|REQUESTS_CA_BUNDLE|SSL_CERT_FILE|GGSHIELD_TOOL_DIRS|DEVELOPER_DIR)=' "$W/gg.env" && ! ran; then ok "PIN10 ggshield starts under an allowlisted environment: none of the caller's PYTHONPATH, PYTHONHOME, proxy, CA-bundle, GGSHIELD_ or DEVELOPER_DIR variables reach it ($(wc -l < "$W/gg.env" | tr -d ' ') variables)"
else bad "PIN10 (gg.env: $( [ -s "$W/gg.env" ] && grep -E '^(PYTHONPATH|PYTHONHOME|HTTPS_PROXY|REQUESTS_CA_BUNDLE|SSL_CERT_FILE|GGSHIELD_TOOL_DIRS|DEVELOPER_DIR)=' "$W/gg.env" | tr '\n' ' ' || echo 'ggshield did not start'): $(tr '\n' ' ' < "$W/PIN10.out" | cut -c1-160))"; fi
# ---- round 5 (6 Dec 2026, security's read of round 4): F1 the remote listing's transport, F2 the python user site, F3 the caller's git and GIT_EXEC_PATH
# PIN11 (F3): a `git` first on the caller's PATH, and a git-remote helper in a caller's GIT_EXEC_PATH folder, are never run. The first would answer the
# empty-tree and rev-list questions; the second is found for a URL whose scheme names it (git-remote-ggtest) and would answer the remote listing.
FG=$W/fakegit; mkdir -p "$FG" "$W/xp"
printf '#!/bin/sh\necho "git $*" >> "%s/ran"\nexit 1\n' "$W" > "$FG/git"; chmod 755 "$FG/git"
printf '#!/bin/sh\necho "helper $*" >> "%s/ran"\nexit 1\n' "$W" > "$W/xp/git-remote-ggtest"; chmod 755 "$W/xp/git-remote-ggtest"
rm -f "$W/ran"
( cd "$W/repo" && printf '%s\n' "$LINE" | env -i PATH="$FG:$A:$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 GIT_EXEC_PATH="$W/xp" \
    sh "$SCAN" origin "ggtest://decoy/x" ) > "$W/PIN11.out" 2>&1 </dev/null; rc11=$?
if ! ran; then ok "PIN11 a git first on the caller's PATH and a remote helper in the caller's GIT_EXEC_PATH are not run (rc=$rc11)"
else bad "PIN11 the caller's git or helper ran (rc=$rc11): $(tr '\n' ' ' < "$W/ran" 2>/dev/null | cut -c1-120) / $(tr '\n' ' ' < "$W/PIN11.out" | cut -c1-120)"; fi
# PIN12 (F1): GIT_SSH_COMMAND, GIT_SSH and GIT_PROXY_COMMAND of the caller are not used for the remote listing (a remote over ssh would run them)
printf '#!/bin/sh\necho "ssh-env $*" >> "%s/ran"\nexit 1\n' "$W" > "$W/sshlog"; chmod 755 "$W/sshlog"
rm -f "$W/ran"; scan PIN12 GIT_SSH_COMMAND="$W/sshlog" GIT_SSH="$W/sshlog" GIT_PROXY_COMMAND="$W/sshlog"
( cd "$W/repo" && printf '%s\n' "$LINE" | env -i PATH="$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="$W/sshlog" GIT_SSH="$W/sshlog" GIT_PROXY_COMMAND="$W/sshlog" \
    sh "$SCAN" origin "ssh://127.0.0.1:1/x.git" ) > "$W/PIN12.out" 2>&1 </dev/null; rc12=$?
if ! ran && [ "$rc12" -eq 1 ]; then ok "PIN12 the caller's GIT_SSH_COMMAND, GIT_SSH and GIT_PROXY_COMMAND are not used for the remote listing (refused, rc=$rc12)"
else bad "PIN12 (rc=$rc12 ran=$(ran && echo yes || echo no): $(tr '\n' ' ' < "$W/PIN12.out" | cut -c1-140))"; fi
# PIN13 (F1, F3): the interpreter that makes the remote listing sees none of the transport variables, GIT_EXEC_PATH, or a caller's PATH folder
mkdir -p "$W/pyenv"; printf '#!/bin/sh\nenv > "%s/py.env2"\nexec /usr/bin/python3 "$@"\n' "$W" > "$W/pyenv/python3"; chmod 755 "$W/pyenv/python3"
rm -f "$W/py.env2" "$W/ran"; tcopy PIN13 "$W/good:$W/pyenv"
( cd "$W/repo" && printf '%s\n' "$LINE" | env -i PATH="$A:$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 \
    GIT_SSH_COMMAND=x GIT_SSH=x GIT_PROXY_COMMAND=x GIT_SSL_NO_VERIFY=1 GIT_SSL_CAINFO="$W/evil" GIT_EXEC_PATH="$W/xp" GIT_ASKPASS=x SSH_ASKPASS=x https_proxy=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9 all_proxy=x NO_PROXY=x SSL_CERT_FILE="$W/evil" SSL_CERT_DIR="$W/evil" CURL_CA_BUNDLE="$W/evil" \
    sh "$SCANF" origin "$W/remote.git" ) > "$W/PIN13.out" 2>&1 </dev/null
if [ -s "$W/py.env2" ] && ! grep -Eqi '^(GIT_SSH|GIT_SSH_COMMAND|GIT_PROXY_COMMAND|GIT_SSL_[A-Z]*|GIT_EXEC_PATH|GIT_ASKPASS|SSH_ASKPASS|[a-z_]*proxy|SSL_CERT_FILE|SSL_CERT_DIR|CURL_CA_BUNDLE)=' "$W/py.env2" && grep -q '^PATH=.*:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin$' "$W/py.env2" && ! grep -q "^PATH=.*$A" "$W/py.env2"; then ok "PIN13 the listing's interpreter gets no transport variable, no GIT_EXEC_PATH and a PATH without the caller's folders"
else bad "PIN13 (seen: $(grep -Ei '^(GIT_|[a-z_]*proxy|SSL_|CURL_|SSH_|PATH)' "$W/py.env2" 2>/dev/null | tr '\n' ' ' | cut -c1-240))"; fi
# PIN14 (F1): the repository's own config naming the transport refuses the push (ssh command, proxy, TLS settings, a protocol's permission), the same repo without it passes
for kv in 'core.sshCommand=/bin/false' 'http.proxy=http://127.0.0.1:9' 'http.sslVerify=false' 'http.sslCAInfo=/tmp/x' 'http.https://h/.proxy=http://127.0.0.1:9' 'protocol.ext.allow=always' 'ssh.variant=simple' 'core.gitProxy=/bin/false'; do
    k=${kv%%=*}; v=${kv#*=}; git -C "$W/repo" config "$k" "$v"
    scan PIN14; rcx=$RC
    git -C "$W/repo" config --unset-all "$k"
    if [ "$rcx" -eq 1 ] && grep -q 'sets the transport used to list the remote' "$W/PIN14.out"; then ok "PIN14 repository config $k refuses the push"
    else bad "PIN14 repository config $k (rc=$rcx: $(tr '\n' ' ' < "$W/PIN14.out" | cut -c1-140))"; fi
done
# PIN14 (round 6, security F1): the same keys in the GLOBAL file (the caller's GIT_CONFIG_GLOBAL, or the file HOME and XDG_CONFIG_HOME point at) refuse the push too, per-URL keys included
for kv in 'http.proxy=http://127.0.0.1:9' 'http.https://h/.proxy=http://127.0.0.1:9' 'http.https://h/.sslVerify=false' 'http.https://h/.sslCAInfo=/tmp/x' 'core.sshCommand=/bin/false'; do
    k=${kv%%=*}; v=${kv#*=}; rm -f "$W/g.cfg"; git config --file "$W/g.cfg" "$k" "$v"
    scan PIN14g GIT_CONFIG_GLOBAL="$W/g.cfg"; rcx=$RC
    if [ "$rcx" -eq 1 ] && grep -q 'sets the transport used to list the remote' "$W/PIN14g.out"; then ok "PIN14 global config $k refuses the push"
    else bad "PIN14 global config $k (rc=$rcx: $(tr '\n' ' ' < "$W/PIN14g.out" | cut -c1-140))"; fi
done
# PIN14 via HOME: the caller's HOME names a .gitconfig with a per-URL key (no GIT_CONFIG_GLOBAL)
mkdir -p "$W/hm"; git config --file "$W/hm/.gitconfig" 'http.https://h/.proxy' http://127.0.0.1:9
scan PIN14h HOME="$W/hm" GIT_CONFIG_GLOBAL="$W/hm/.gitconfig"
if [ "$RC" -eq 1 ] && grep -q 'sets the transport used to list the remote' "$W/PIN14h.out"; then ok "PIN14 a per-URL key in the home's .gitconfig refuses the push"
else bad "PIN14 home .gitconfig per-URL key (rc=$RC: $(tr '\n' ' ' < "$W/PIN14h.out" | cut -c1-140))"; fi
# PIN14c: a credential helper in the global file is not a transport key: the scan goes on
rm -f "$W/g.cfg"; git config --file "$W/g.cfg" credential.helper store
scan PIN14c GIT_CONFIG_GLOBAL="$W/g.cfg"
if [ "$RC" -eq 0 ] || grep -q 'is deleted, nothing to scan' "$W/PIN14c.out"; then ok "PIN14c a global credential.helper does not refuse the push (rc=$RC)"
else bad "PIN14c (rc=$RC: $(tr '\n' ' ' < "$W/PIN14c.out" | cut -c1-140))"; fi
# PIN14d: a `git config` that fails (exit 3 from a stub git, first in the test copy's tool folder) refuses the push instead of counting as "no transport key"
mkdir -p "$W/gitstub"; cp "$W/good/ggshield" "$W/gitstub/ggshield"
printf '#!/bin/sh\nif [ "$1" = config ]; then exit 3; fi\nexec /usr/bin/git "$@"\n' > "$W/gitstub/git"; chmod 755 "$W/gitstub/git"
tcopy PIN14d "$W/gitstub:/usr/bin"; scan PIN14d
if [ "$RC" -eq 1 ] && grep -q 'cannot read the git config to check the transport' "$W/PIN14d.out"; then ok "PIN14d a failing git config refuses the push"
else bad "PIN14d (rc=$RC: $(tr '\n' ' ' < "$W/PIN14d.out" | cut -c1-140))"; fi
SCANF=$SCAN
scan PIN14b
if [ "$RC" -eq 0 ] || grep -q 'is deleted, nothing to scan' "$W/PIN14b.out"; then ok "PIN14b without such a setting the scan goes on (rc=$RC)"
else bad "PIN14b (rc=$RC: $(tr '\n' ' ' < "$W/PIN14b.out" | cut -c1-140))"; fi
# PIN15 (F2): ggshield starts with PYTHONNOUSERSITE=1 (so a user site-packages folder, which the user can write, is not on its path), from the PIN10 run
if [ -s "$W/gg.env" ] && grep -qx 'PYTHONNOUSERSITE=1' "$W/gg.env"; then ok "PIN15 ggshield starts with PYTHONNOUSERSITE=1"
else bad "PIN15 PYTHONNOUSERSITE=1 is not in ggshield's environment"; fi
# PIN16 (round 24, 9 Dec 2026, security): no credential reaches stderr. A fake token in the push URL's userinfo, or in a per-URL config key,
# must not be printed when the push is refused. [red-on-old] the scan at 89082f7 prints the URL and the key whole.
TOK=FAKETOKENpin16Zq9
scanu() { # NAME URL [VAR=VAL...] : as scan, with the push URL given
    n=$1; u=$2; shift 2
    ( cd "$W/repo" && printf '%s\n' "$LINE" | env -i PATH="$A:$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 "$@" sh "$SCANF" origin "$u" ) > "$W/$n.out" 2>&1 </dev/null
    RC=$?; }
# PIN16a: the remote cannot be listed (nothing listens on port 9): refused, and the token is not printed
scanu PIN16a "https://user:$TOK@127.0.0.1:9/r.git"
if [ "$RC" -eq 1 ] && grep -q 'cannot list the refs of the remote (https://…@127.0.0.1:9/r.git)' "$W/PIN16a.out" && ! grep -q "$TOK" "$W/PIN16a.out"; then ok "PIN16a a failed listing does not print the URL's token"
else bad "PIN16a (rc=$RC token-printed=$(grep -c "$TOK" "$W/PIN16a.out"): $(tr '\n' ' ' < "$W/PIN16a.out" | sed "s/$TOK/<TOKEN>/g" | cut -c1-200))"; fi
# PIN16b: the URL is rewritten by an insteadOf: refused, and the token is not printed
git -C "$W/repo" config "url.https://elsewhere.invalid/.insteadOf" "https://user:$TOK@h.invalid/"
scanu PIN16b "https://user:$TOK@h.invalid/r.git"
git -C "$W/repo" config --remove-section "url.https://elsewhere.invalid/"
if [ "$RC" -eq 1 ] && grep -q 'is rewritten by a url' "$W/PIN16b.out" && ! grep -q "$TOK" "$W/PIN16b.out"; then ok "PIN16b a rewritten URL is refused without printing its token"
else bad "PIN16b (rc=$RC token-printed=$(grep -c "$TOK" "$W/PIN16b.out"): $(tr '\n' ' ' < "$W/PIN16b.out" | sed "s/$TOK/<TOKEN>/g" | cut -c1-200))"; fi
# PIN16c: a per-URL transport key whose URL holds a token: refused, the key is shown masked (http.…proxy), the token is not printed
git -C "$W/repo" config "http.https://user:$TOK@h.invalid/.proxy" http://127.0.0.1:9
scan PIN16c
git -C "$W/repo" config --unset-all "http.https://user:$TOK@h.invalid/.proxy"
if [ "$RC" -eq 1 ] && grep -q 'sets the transport used to list the remote (http.…proxy' "$W/PIN16c.out" && ! grep -q "$TOK" "$W/PIN16c.out"; then ok "PIN16c a per-URL key is shown masked, without its token"
else bad "PIN16c (rc=$RC token-printed=$(grep -c "$TOK" "$W/PIN16c.out"): $(tr '\n' ' ' < "$W/PIN16c.out" | sed "s/$TOK/<TOKEN>/g" | cut -c1-200))"; fi
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
