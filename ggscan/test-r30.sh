#!/bin/bash
# test-r30.sh -- round 30 Fix 3 rows: an https:// remote whose credential is a vault reference is listed (git ls-remote) through the vault's proxy (10 Dec 2026).
#   bash test-r30.sh r30 [WORKDIR]   this tree: every row PASS.  Run it against an older scan to see the [red-on-old] rows FAIL.
# Two kinds of row, both with local stand-ins only (no real forge, no real credential, no real vault, no sudo, no install, no network beyond 127.0.0.1):
#   shim rows: a `git` shim first on the scan's PATH records, for the ls-remote child ONLY, which proxy variables it sees (names and yes/no, never a value),
#              whether `-c http.proxy=` was passed, and then answers like a forge behind the proxy (lists the local bare repo) only when HTTPS_PROXY equals the
#              fake vault value and no empty http.proxy was passed; otherwise "Credentials are incorrect" (rc 128), as the real forge does without the proxy.
#   real rows: the real /usr/bin/git, a local CONNECT proxy and a local TLS server whose certificate the system does NOT trust: the proxy must be reached
#              (its log), the certificate must be refused (the server logs a failed handshake and never sees a request) and the push is refused.
# The proxy values are fakes; the token string below is searched for in every output the scan writes.
V=${1:?r30}
SRC=$(cd "$(dirname "$0")" && pwd -P)
W=${2:-/private/tmp/qd-scratch/prepush-r30/run/t-$V}
[ "$(id -u)" -ne 0 ] || { echo "run as the user, not root" >&2; exit 2; }
mkdir -p "$W" && [ -z "$(ls -A "$W")" ] || { echo "WORKDIR $W must be empty" >&2; exit 2; }
pass=0; fail=0
ok() { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
GITPATH=/opt/homebrew/bin:/usr/bin:/bin
g() { env -i PATH=$GITPATH HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 git "$@"; }
row() { local r=$1 t=$2 d=$3; shift 3; if "$@"; then ok "$r [$t] ($V) $d"; else bad "$r [$t] ($V) $d"; fi; }
STUB=$W/stub; mkdir -p "$STUB" "$W/logs" "$W/tmp"
PORTS=$(python3 -I -c 'import socket
s=[socket.socket() for _ in range(2)]
[x.bind(("127.0.0.1",0)) for x in s]
print(*[x.getsockname()[1] for x in s])'); set -- $PORTS; PXPORT=$1; TLSPORT=$2
TOKEN=TOK123abc
VAULT="http://gitguardian:$TOKEN@127.0.0.1:$PXPORT"
cat > "$STUB/ggshield" <<'PYEOF'
#!/usr/bin/env python3
import sys, os, json, subprocess, re
a = sys.argv[1:]
if a[:1] == ["--version"]:
    print("ggshield, version 1.57.0"); sys.exit(0)
with open(os.environ["SCANLOG"], "a") as f:
    f.write("ggshield_ran https_proxy_%s\n" % ("set" if "HTTPS_PROXY" in os.environ else "unset"))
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
cat > "$STUB/git" <<'PYEOF'
#!/usr/bin/env python3
import sys, os
REAL = "/usr/bin/git"
a = sys.argv[1:]
if "ls-remote" in a and "--refs" in a and "--get-url" not in a and not os.environ.get("SHIMOFF"):
    url = a[-1]
    scheme = url.split("://")[0] if "://" in url else "path"
    others = ",".join(sorted(k for k in os.environ if k.lower().endswith("proxy") and k != "HTTPS_PROXY")) or "none"
    emptyc = "yes" if "http.proxy=" in a else "no"
    have = "HTTPS_PROXY" in os.environ
    match = have and os.environ["HTTPS_PROXY"] == os.environ["SHIMEXPECT"]
    with open(os.environ["SHIMLOG"], "a") as f:
        f.write("ls scheme=%s proxy=%s match=%s emptyc=%s others=%s\n" % (scheme, "yes" if have else "no", "yes" if match else "no", emptyc, others))
    with open(os.environ["SHIMLOG"], "a") as f:
        f.write("ls-trace vars=%s\n" % (",".join(sorted(k for k in os.environ if k.startswith("GIT_TRACE"))) or "none"))
    if scheme == "https" and not (match and emptyc == "no"):
        sys.stderr.write("fatal: Authentication failed: Credentials are incorrect\n"); sys.exit(128)
    a[-1] = os.environ["SHIMBARE"]
os.execv(REAL, [REAL] + a)
PYEOF
chmod 755 "$STUB/ggshield" "$STUB/git"
cat > "$W/px.py" <<'PYEOF'
import socket, threading, sys
LOG, PORT, TLSPORT = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
def pipe(a, b):
    try:
        while True:
            d = a.recv(65536)
            if not d: break
            b.sendall(d)
    except Exception: pass
    finally:
        try: b.shutdown(socket.SHUT_WR)
        except Exception: pass
def h(c):
    # like the vault's proxy: the first CONNECT gets a 407 challenge (git lets curl choose the method, so the credential is sent only after it), the second is tunnelled
    buf = b""
    while True:
        while b"\r\n\r\n" not in buf:
            d = c.recv(4096)
            if not d: return
            buf += d
        first = buf.split(b"\r\n")[0].decode()
        open(LOG, "a").write("%s\n" % first)
        if b"proxy-authorization:" in buf.lower() or not first.startswith("CONNECT"): break
        c.sendall(b"HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Basic realm=\"x\"\r\nContent-Length: 0\r\n\r\n")
        buf = buf.split(b"\r\n\r\n", 1)[1]
    if not first.startswith("CONNECT"): c.close(); return
    u = socket.create_connection(("127.0.0.1", TLSPORT))
    c.sendall(b"HTTP/1.1 200 Connection established\r\n\r\n")
    threading.Thread(target=pipe, args=(c, u), daemon=True).start(); pipe(u, c)
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1", PORT)); s.listen(20)
while True:
    c, _ = s.accept(); threading.Thread(target=h, args=(c,), daemon=True).start()
PYEOF
cat > "$W/tls.py" <<'PYEOF'
import socket, ssl, sys, threading
PORT, CRT, KEY, LOG = int(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4]
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); ctx.load_cert_chain(CRT, KEY)
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1", PORT)); s.listen(20)
def h(c):
    try:
        t = ctx.wrap_socket(c, server_side=True); d = t.recv(4096)
        open(LOG, "a").write("tls-request %s\n" % d.split(b"\r\n")[0].decode())
        t.sendall(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"); t.close()
    except Exception:
        open(LOG, "a").write("tls-handshake-failed\n")
while True:
    c, _ = s.accept(); threading.Thread(target=h, args=(c,), daemon=True).start()
PYEOF
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$W/k.pem" -out "$W/c.pem" -days 2 -subj /CN=forge.test -addext subjectAltName=DNS:forge.test >/dev/null 2>&1 || { echo "openssl failed" >&2; exit 2; }
: > "$W/px.log"; : > "$W/tls.log"
python3 -I "$W/tls.py" "$TLSPORT" "$W/c.pem" "$W/k.pem" "$W/tls.log" </dev/null >/dev/null 2>&1 & TLSPID=$!
python3 -I "$W/px.py" "$W/px.log" "$PXPORT" "$TLSPORT" </dev/null >/dev/null 2>&1 & PXPID=$!
trap 'kill $TLSPID $PXPID 2>/dev/null' EXIT
sleep 1
HD=$W/h/ggshield-git-hooks
mkdir -p "$W/h" && . "$SRC/render-test-scan.sh" && render_hooks_copy "$SRC/files" "$HD" "$STUB:/usr/local/bin:/usr/bin" || exit 2
D=$W/d; BARE=$W/d.git
g init -q -b main --bare "$BARE" && g init -q -b main "$D" && g -C "$D" config user.email t@t && g -C "$D" config user.name t \
    && g -C "$D" config commit.gpgsign false && g -C "$D" remote add origin "$BARE" && echo base > "$D/a.txt" \
    && g -C "$D" add -A && g -C "$D" commit -q -m B || { echo "fixture failed" >&2; exit 2; }
LOC=$(g -C "$D" rev-parse HEAD)
HTTPSURL=https://forge.test:$TLSPORT/x.git
# scan ROW URL VAR=VALUE...: a new-branch push scan to URL (the 4th argument of the hook) with those extra variables; sets RC
scan() {
    local row=$1 url=$2; shift 2
    rm -f "$W/logs/$row.log" "$W/logs/$row.shim"
    : > "$W/px.log"; : > "$W/tls.log"
    ( cd "$D" && printf 'refs/heads/feat %s refs/heads/feat %s\n' "$LOC" 0000000000000000000000000000000000000000 | env -i PATH="$STUB:$GITPATH" HOME=/nonexistent \
        GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 TMPDIR="$W/tmp" SCANLOG="$W/logs/$row.log" SHIMLOG="$W/logs/$row.shim" \
        SHIMEXPECT="$VAULT" SHIMBARE="$BARE" "$@" sh "$HD/ggshield-prepush-scan" origin "$url" ) > "$W/logs/$row.out" 2>&1 </dev/null
    RC=$?; }
shim() { grep -q -- "$2" "$W/logs/$1.shim" 2>/dev/null; }
ran() { grep -q '^ggshield_ran' "$W/logs/$1.log" 2>/dev/null; }
goes() { [ "$RC" -eq 0 ] && ran "$1" && shim "$1" "$2"; }
refused() { [ "$RC" -ne 0 ] && ! ran "$1" && shim "$1" "$2"; }
leak() { ! grep -rq -- "$TOKEN" "$W/logs" 2>/dev/null; }

scan S1 "$HTTPSURL" HTTPS_PROXY="$VAULT"
row S1-HTTPS-LISTS red-on-old "https remote, vault proxy: the listing gets HTTPS_PROXY (matching), no empty http.proxy, no other proxy variable; a clean push goes through" \
    goes S1 'scheme=https proxy=yes match=yes emptyc=no others=none$'
scan S2 "$HTTPSURL" https_proxy="$VAULT"
row S2-LOWERCASE red-on-old "lowercase https_proxy alone (vault form) reaches the listing as HTTPS_PROXY" goes S2 'scheme=https proxy=yes match=yes emptyc=no others=none$'
scan S3 "$HTTPSURL" HTTPS_PROXY="$VAULT" HTTP_PROXY="$VAULT" http_proxy="$VAULT" ALL_PROXY="$VAULT" all_proxy="$VAULT" NO_PROXY=forge.test,127.0.0.1 no_proxy=forge.test \
    https_proxy="$VAULT" Https_Proxy=http://evil.example:2 FTP_PROXY=http://evil.example:3 GIT_PROXY_COMMAND=/x CURL_CA_BUNDLE=/x/ca.pem SSL_CERT_FILE=/x/ca.pem
row S3-ONLY-HTTPS_PROXY red-on-old "with HTTP_PROXY, ALL_PROXY, NO_PROXY (both cases), a second https_proxy (round 33: the SAME vault value, a different one drops both: S3B), FTP_PROXY set: the child sees exactly one proxy variable, HTTPS_PROXY" \
    goes S3 'scheme=https proxy=yes match=yes emptyc=no others=none$'
scan S3B "$HTTPSURL" HTTPS_PROXY="$VAULT" https_proxy=http://evil.example:1
row S3B-BOTH-DIFFER red-on-old "round 33: HTTPS_PROXY the vault value and a different lower-case https_proxy (git lets that one win): no proxy is passed, the listing is direct with the empty http.proxy" \
    refused S3B 'proxy=no match=no emptyc=yes others=none$'
scan S4 "$HTTPSURL" HTTPS_PROXY=http://evil.example:1
row S4-NON-VAULT green-both "a non-vault proxy value is dropped: listing without any proxy and with the empty http.proxy (direct); a forge needing the proxy refuses" \
    refused S4 'scheme=https proxy=no match=no emptyc=yes others=none$'
scan S5 "ssh://git@forge.test/x.git" HTTPS_PROXY="$VAULT"
row S5-SSH-UNCHANGED green-both "an ssh remote with the vault proxy set is listed exactly as before: no proxy variable, empty http.proxy" goes S5 'scheme=ssh proxy=no match=no emptyc=yes others=none$'
scan S6 "$HTTPSURL" HTTPS_PROXY="http://gitguardian:T#K@127.0.0.1:$PXPORT"
row S6-HASH-TOKEN green-both "a token containing # is dropped: the listing goes without the proxy (and the https forge that needs it refuses)" refused S6 'scheme=https proxy=no match=no emptyc=yes others=none$'
scan S7 "http://forge.test:$TLSPORT/x.git" HTTPS_PROXY="$VAULT"
row S7-PLAIN-HTTP green-both "an http:// remote (not https://) gets no proxy variable and keeps the empty http.proxy" goes S7 'scheme=http proxy=no match=no emptyc=yes others=none$'
scan S8 "$BARE" HTTPS_PROXY="$VAULT"
row S8-PATH green-both "a path remote gets no proxy variable and keeps the empty http.proxy" goes S8 'scheme=path proxy=no match=no emptyc=yes others=none$'
row S9-NO-LEAK green-both "the token string is in no output of the scan, no ggshield log and no shim log, in any row so far" leak

# real git (no shim): which proxy setting wins, and that the proxy is reached but a certificate the system does not trust is refused
scan R1 "$HTTPSURL" SHIMOFF=1 HTTPS_PROXY="$VAULT"
# The refused certificate shows in tls.log in one of two forms, by TLS library. macOS (Secure Transport / LibreSSL builds): the server's handshake fails, tls.py logs
# "tls-handshake-failed". Linux / OpenSSL: the client sends its alert only after the server's handshake call has returned, so wrap_socket succeeds, recv gets EOF or a reset, and
# tls.py logs "tls-request " with an EMPTY request line (never a "tls-handshake-failed"). Either form means the certificate was refused; a request line with text never does
# (the last condition).
real_proxied() { [ "$RC" -ne 0 ] && ! ran "$1" && grep -q "^CONNECT forge.test:$TLSPORT " "$W/px.log" && { grep -q '^tls-handshake-failed' "$W/tls.log" || grep -qx 'tls-request ' "$W/tls.log"; } && ! grep -q '^tls-request [^[:space:]]' "$W/tls.log"; }
row R1-REAL-PROXY-REACHED-CERT-REFUSED red-on-old "real git: the listing reaches the proxy (CONNECT), the untrusted certificate is refused (handshake fails, no request reaches the server), the push is refused" real_proxied R1
scan R2 "$HTTPSURL" SHIMOFF=1 HTTPS_PROXY="$VAULT" NO_PROXY=forge.test no_proxy=forge.test
row R2-REAL-NO_PROXY red-on-old "real git: NO_PROXY naming the forge does not make the listing go direct" real_proxied R2
scan R3 "$HTTPSURL" SHIMOFF=1 HTTPS_PROXY=http://evil.example:1
row R3-REAL-NON-VAULT green-both "real git: a non-vault proxy value: no CONNECT anywhere, the listing is direct (cannot resolve forge.test) and the push is refused" \
    bash -c '[ "$1" -ne 0 ] && [ ! -s "$2" ] && [ ! -s "$3" ]' _ "$RC" "$W/px.log" "$W/tls.log"
# round 31 nit 1: GIT_TRACE_CURL=1 with GIT_TRACE_REDACT=0 makes git print the Proxy-Authorization header (the vault token). Both are dropped for the listing child, like GIT_CURL_*.
scan T1 "$HTTPSURL" HTTPS_PROXY="$VAULT" GIT_TRACE_CURL=1 GIT_TRACE_REDACT=0 GIT_TRACE_CURL_NO_DATA=1
row T1-TRACE-VARS-DROPPED red-on-old "the listing child sees no GIT_TRACE_CURL, GIT_TRACE_CURL_NO_DATA or GIT_TRACE_REDACT (and still gets the proxy)" \
    goes T1 'ls-trace vars=none$'
scan T2 "$HTTPSURL" SHIMOFF=1 HTTPS_PROXY="$VAULT" GIT_TRACE_CURL=1 GIT_TRACE_REDACT=0
row T2-REAL-TRACE-NO-AUTH-HEADER red-on-old "real git with GIT_TRACE_CURL=1 GIT_TRACE_REDACT=0: no Proxy-Authorization header in anything the scan prints or logs" \
    bash -c '! grep -rqi "proxy-authorization" "$1"' _ "$W/logs"
row R4-NO-LEAK green-both "the token string is in no output of the real-git rows either" leak
echo "== $V: $pass PASS $fail FAIL"
[ "$fail" -eq 0 ]
