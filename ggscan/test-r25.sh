#!/bin/bash
# test-r25.sh -- round 25 rows: the scan lets the GitGuardian vault's local HTTPS proxy reach ggshield, and nothing else of the proxy/CA environment (10 Dec 2026).
#   bash test-r25.sh r25 [WORKDIR]   this tree: every row PASS.  Run it against an older scan to see the [red-on-old] rows FAIL.
# ggshield's stored key is a vault reference; the vault's proxy fills in the value. The scan ran the judge and ggshield under `env -i` without
# HTTPS_PROXY, so every push was refused ("Invalid GitGuardian API key"). Now exactly `http://gitguardian:TOKEN@127.0.0.1:PORT` passes, as HTTPS_PROXY.
# The stub ggshield logs only WHETHER HTTPS_PROXY is set and which other names are present, never a value. The proxy values used here are fakes.
# Runs the hook folder's ggshield-prepush-scan (a test copy). No sudo, no install, no network; WORKDIR must be empty.
V=${1:?r25}
SRC=$(cd "$(dirname "$0")" && pwd -P)
W=${2:-/private/tmp/qd-scratch/prepush-r25/run/t-$V}
[ "$(id -u)" -ne 0 ] || { echo "run as the user, not root" >&2; exit 2; }
mkdir -p "$W" && [ -z "$(ls -A "$W")" ] || { echo "WORKDIR $W must be empty" >&2; exit 2; }
TREE=$SRC
pass=0; fail=0
ok() { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
GITPATH=/opt/homebrew/bin:/usr/bin:/bin
g() { env -i PATH=$GITPATH HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 git "$@"; }
row() { local r=$1 t=$2 d=$3; shift 3; if "$@"; then ok "$r [$t] ($V) $d"; else bad "$r [$t] ($V) $d"; fi; }
STUB=$W/stub; mkdir -p "$STUB" "$W/logs" "$W/tmp"
cat > "$STUB/ggshield" <<'PYEOF'
#!/usr/bin/env python3
import sys, os, json, subprocess
a = sys.argv[1:]
if a[:1] == ["--version"]:
    print("ggshield, version 1.57.0"); sys.exit(0)
names = ["REQUESTS_CA_BUNDLE", "SSL_CERT_FILE", "CURL_CA_BUNDLE", "NO_PROXY", "no_proxy", "ALL_PROXY", "all_proxy", "HTTP_PROXY", "http_proxy", "https_proxy"]
with open(os.environ["SCANLOG"], "a") as f:
    f.write("https_proxy_%s others=%s\n" % ("set" if "HTTPS_PROXY" in os.environ else "unset", ",".join(n for n in names if n in os.environ) or "none"))
import re
commits = subprocess.run(["git", "rev-list", *a[-1].split(), "--"], capture_output=True, text=True, check=True).stdout.split()
scans = []
for c in commits:
    out = subprocess.run(["git", "show", c, "--raw", "-z", "--patch"], capture_output=True).stdout
    ents = []
    for ch in re.split(rb"(?:^|\n|\0)diff --git ", out)[1:]:
        m = re.search(rb"(?m)^\+\+\+ b/(.*)$", ch) or re.search(rb"(?m)^--- a/(.*)$", ch)
        if m: ents.append({"filename": m.group(1).rstrip(b"\t").decode(), "total_incidents": 0, "incidents": []})
    scans.append({"type": "commit", "id": c, "total_incidents": 0, "entities_with_incidents": ents})
print(json.dumps({"type": "commit-range", "total_incidents": 0, "scans": scans}))
PYEOF
chmod 755 "$STUB/ggshield"
HD=$W/h/ggshield-git-hooks
mkdir -p "$W/h" && . "$SRC/render-test-scan.sh" && render_hooks_copy "$TREE/files" "$HD" "$STUB:/usr/local/bin:/usr/bin" || exit 2
D=$W/d; URL=$W/d.git
g init -q -b main --bare "$URL" && g init -q -b main "$D" && g -C "$D" config user.email t@t && g -C "$D" config user.name t \
    && g -C "$D" config commit.gpgsign false && g -C "$D" remote add origin "$URL" && echo base > "$D/a.txt" \
    && g -C "$D" add -A && g -C "$D" commit -q -m B || { echo "fixture failed" >&2; exit 2; }
LOC=$(g -C "$D" rev-parse HEAD)
# scan ROW VAR=VALUE...: a new-branch push scan with those extra variables; the stub's one log line lands in logs/ROW.log; sets RC
scan() {
    local row=$1; shift
    rm -f "$W/logs/$row.log"
    ( cd "$D" && printf 'refs/heads/feat %s refs/heads/feat %s\n' "$LOC" 0000000000000000000000000000000000000000 | env -i PATH="$STUB:$GITPATH" HOME=/nonexistent \
        GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 TMPDIR="$W/tmp" SCANLOG="$W/logs/$row.log" "$@" \
        sh "$HD/ggshield-prepush-scan" origin "$URL" ) > "$W/logs/$row.out" 2>&1 </dev/null
    RC=$?; }
logged() { grep -q -- "$2" "$W/logs/$1.log" 2>/dev/null; }
kept() { [ "$RC" -eq 0 ] && logged "$1" '^https_proxy_set'; }
dropped() { [ "$RC" -eq 0 ] && logged "$1" '^https_proxy_unset'; }
VAULT='http://gitguardian:TOK123abc@127.0.0.1:54321'
scan K5 HTTPS_PROXY=http://gitguardian:Tk-1.a_b~Z@127.0.0.1:54321; row K5-TOKEN-CHARS green-both "a token of letters, digits and . _ ~ - is kept" kept K5
scan K1 HTTPS_PROXY="$VAULT";            row K1-VAULT-FORM red-on-old "HTTPS_PROXY in the vault form reaches ggshield (set, value not logged)" kept K1
scan K2 HTTPS_PROXY="$VAULT/";           row K2-TRAILING-SLASH red-on-old "one trailing slash is kept" kept K2
scan K3 https_proxy="$VAULT";            row K3-LOWERCASE-ONLY red-on-old "lowercase https_proxy alone, vault form, arrives as HTTPS_PROXY" kept K3
# round 33 (security, 13 Dec): git lets the lower-case https_proxy win over HTTPS_PROXY, so when both are set and differ the vault value is NOT passed (before: HTTPS_PROXY was taken, K4 asserted "kept")
scan K4 HTTPS_PROXY="$VAULT" https_proxy=http://evil.example:1; row K4-BOTH-DIFFER red-on-old "valid HTTPS_PROXY with another lowercase value: dropped (both set and different)" dropped K4
scan K7 HTTPS_PROXY="$VAULT" https_proxy="$VAULT"; row K7-BOTH-EQUAL green-both "HTTPS_PROXY and https_proxy both the same vault value: kept" kept K7
n=0
rej() { n=$((n+1)); scan "D$n" "$1"; row "D$n-REJECT" "${3:-green-both}" "dropped: $2" dropped "D$n"; }
rej HTTPS_PROXY=http://gitguardian:T@evil.example:1234 "another host"
rej HTTPS_PROXY=http://gitguardian:T@localhost:1234 "localhost"
rej HTTPS_PROXY=http://gitguardian:T@[::1]:1234 "::1"
rej HTTPS_PROXY=http://gitguardian:T@127.0.0.2:1234 "another loopback address"
rej HTTPS_PROXY=http://other:T@127.0.0.1:1234 "another user"
rej HTTPS_PROXY=http://127.0.0.1:1234 "no userinfo"
rej HTTPS_PROXY=https://gitguardian:T@127.0.0.1:1234 "https scheme"
rej HTTPS_PROXY=http://gitguardian:T@127.0.0.1:1234/path "extra path"
rej HTTPS_PROXY=http://gitguardian:T@127.0.0.1:1234// "two trailing slashes"
rej HTTPS_PROXY="http://gitguardian:T@127.0.0.1:1234?x=1" "query"
rej HTTPS_PROXY=http://gitguardian:T@x@127.0.0.1:1234 "two @ (host is not 127.0.0.1 alone)"
rej HTTPS_PROXY=http://gitguardian:T@127.0.0.1:1234@evil.example:1 "second @ after the port"
rej HTTPS_PROXY="$VAULT http://evil.example:1" "a second proxy after a space"
rej HTTPS_PROXY="http://gitguardian:T T@127.0.0.1:1234" "space in the token"
rej HTTPS_PROXY="$VAULT,http://evil.example:1" "a second proxy after a comma"
rej HTTPS_PROXY=http://gitguardian:@127.0.0.1:1234 "empty token"
rej HTTPS_PROXY=http://gitguardian:T:U@127.0.0.1:1234 "colon in the token"
rej HTTPS_PROXY=http://gitguardian:T/U@127.0.0.1:1234 "slash in the token"
rej HTTPS_PROXY=http://gitguardian:T@127.0.0.1: "empty port"
rej HTTPS_PROXY=http://gitguardian:T@127.0.0.1:123456 "six-digit port"
rej HTTPS_PROXY=http://gitguardian:T@127.0.0.1:12a4 "non-digit port"
rej HTTPS_PROXY= "empty value"
rej HTTPS_PROXY='http://gitguardian:T#K@127.0.0.1:1234' "# in the token (round 30: the token is [A-Za-z0-9._~-] only)" red-on-old
rej HTTPS_PROXY='http://gitguardian:T%40K@127.0.0.1:1234' "% in the token (round 30)" red-on-old
rej HTTPS_PROXY='http://gitguardian:T!K@127.0.0.1:1234' "! in the token (round 30)" red-on-old
rej HTTP_PROXY="$VAULT" "HTTP_PROXY (not HTTPS_PROXY) in vault form"
rej ALL_PROXY="$VAULT" "ALL_PROXY in vault form"
scan D_PREC HTTPS_PROXY=http://evil.example:1 https_proxy="$VAULT"
row D-PREC-UPPER-NOT-VAULT green-both "HTTPS_PROXY set to a non-vault value: dropped even when https_proxy is the vault form" dropped D_PREC
scan C1 HTTPS_PROXY="$VAULT" REQUESTS_CA_BUNDLE=/x/ca.pem SSL_CERT_FILE=/x/ca.pem CURL_CA_BUNDLE=/x/ca.pem NO_PROXY=api.gitguardian.com no_proxy=x ALL_PROXY="$VAULT" all_proxy="$VAULT" HTTP_PROXY="$VAULT" http_proxy="$VAULT"
row C1-OTHERS-DROPPED red-on-old "with the vault proxy kept, no CA variable, NO_PROXY, ALL_PROXY, HTTP_PROXY or lowercase proxy variable reaches ggshield" bash -c 'grep -q "^https_proxy_set others=none$" "$1"' _ "$W/logs/C1.log"
echo "== $V: $pass PASS $fail FAIL"
[ "$fail" -eq 0 ]
