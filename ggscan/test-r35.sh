#!/bin/bash
# test-r35.sh -- round 35 rows (24 Dec 2026). A pushed blob with a NUL byte anywhere in it is refused unless it is known media (magic bytes) or a
# reviewed exception in the USER-owned ~/.config/ggshield-hooks/nul-exceptions names its path and sha-256 (rounds 25 and 25b of 10 Dec, never carried into 26 to 34).
#   bash test-r35.sh [FILES [WORKDIR]]   FILES: the hook files under test (default ./files); with round 34's files the [red-on-old] rows FAIL.
# ggshield treats such a file (UTF-16 .env, keystore, image) as binary and never sends it, so a secret in it went through unscanned (runcove-0cn27.147.2 item 2).
# The stub ggshield below finds FAKESECRET in the text of a commit's patch and, like ggshield, sends nothing for a file git shows as binary.
# Runs the hook folder's ggshield-prepush-scan (a test copy) with that stub. No sudo, no install; WORKDIR must be empty.
V=r35
SRC=$(cd "$(dirname "$0")" && pwd -P)
FILES=$(cd "${1:-$SRC/files}" && pwd -P) || exit 2
W=${2:-}; [ -n "$W" ] || { W=$(mktemp -d /private/tmp/test-r35.XXXXXX) || exit 2; trap 'rm -rf "$W"' EXIT; }
[ "$(id -u)" -ne 0 ] || { echo "run as the user, not root" >&2; exit 2; }
mkdir -p "$W" && [ -z "$(ls -A "$W")" ] || { echo "WORKDIR $W must be empty" >&2; exit 2; }
pass=0; fail=0
ok() { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
GITPATH=/opt/homebrew/bin:/usr/bin:/bin; [ -z "${R35_GIT:-}" ] || GITPATH=$W/gitbin:$GITPATH   # R35_GIT: the git to test with (default Homebrew's)
g() { env -i PATH=$GITPATH HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 git "$@"; }
row() { local r=$1 t=$2 d=$3; shift 3; if "$@"; then ok "$r [$t] ($V) $d"; else bad "$r [$t] ($V) $d"; fi; }
STUB=$W/stub; mkdir -p "$STUB" "$W/logs" "$W/tmp"
cat > "$STUB/ggshield" <<'PYEOF'
#!/usr/bin/env python3
import sys, re, json, subprocess
a = sys.argv[1:]
if a[:1] == ["--version"]:
    print("ggshield, version 1.57.0"); sys.exit(0)
commits = subprocess.run(["git", "rev-list", *a[-1].split(), "--"], capture_output=True, text=True, check=True).stdout.split()
scans, tot = [], 0
for c in commits:
    out = subprocess.run(["git", "show", c, "--raw", "-z", "--patch"], capture_output=True).stdout
    n = 0; ents = []
    for ch in re.split(rb"(?:^|\n|\0)diff --git ", out)[1:]:
        m = re.search(rb"(?m)^\+\+\+ b/(.*)$", ch) or re.search(rb"(?m)^--- a/(.*)$", ch)
        hit = bool(m and any(b"FAKESECRET" in l for l in ch[m.end():].split(b"\n") if l.startswith(b"+")))
        if m: ents.append({"filename": m.group(1).rstrip(b"\t").decode(), "total_incidents": int(hit), "incidents": [{"type": "Fake"}] if hit else []})
        if hit: n = 1
    tot += n
    scans.append({"type": "commit", "id": c, "total_incidents": n, "entities_with_incidents": ents})
print(json.dumps({"type": "commit-range", "total_incidents": tot, "scans": scans}))
sys.exit(1 if tot else 0)
PYEOF
chmod 755 "$STUB/ggshield"
# the scan looks in the stub's folder first, so a git there is the one both the fixtures and the scan use
[ -z "${R35_GIT:-}" ] || { mkdir "$W/gitbin" && printf '#!/bin/sh\nexec %s "$@"\n' "$R35_GIT" > "$W/gitbin/git" && chmod 755 "$W/gitbin/git" && cp "$W/gitbin/git" "$STUB/git" || exit 2; }
HD=$W/h/ggshield-git-hooks
mkdir -p "$W/h" && . "$SRC/render-test-scan.sh" && render_hooks_copy "$FILES" "$HD" "$STUB:/usr/local/bin:/usr/bin" || exit 2
# round 25b: the scan reads the user's exceptions file under the home from the password database; the test copy of ggshield-precheck.py gets that ONE line rewritten to a scratch home (an older precheck has no such line and is left alone)
UH=$W/uhome; UX=$UH/.config/ggshield-hooks/nul-exceptions; mkdir -p "$UH"
python3 - "$HD/ggshield-precheck.py" "$UH" <<'PYEOF' || exit 2
import sys
p, h = sys.argv[1], sys.argv[2]
L = "def user_home(): return pwd.getpwuid(os.getuid()).pw_dir  # one line: the suites' test copy rewrites it; never $HOME"
s = open(p).read()
n = s.count(L)
if n > 1: sys.exit("user_home line found %d times" % n)
if n == 1: open(p, "w").write(s.replace(L, "def user_home(): return " + repr(h)))
PYEOF
commit() { g -C "$D" add -A && g -C "$D" commit -q -m "$1"; }
HX=$HD.exceptions
nul() { python3 -c 'import sys; open(sys.argv[1],"wb").write(sys.argv[2].encode("utf-16"))' "$1" "${2:-FAKESECRET}"; }   # UTF-16 text: a NUL in its first bytes
nulsha() { shasum -a 256 "$1" | cut -d' ' -f1; }
# fx NAME: a bare remote and a clone D; base commit B (a text file, pushed). Then each row adds its own commit and scans a push of it as a new branch.
fx() {
    D=$W/$1; URL=$W/$1.git
    g init -q -b main --bare "$URL" && g init -q -b main "$D" && g -C "$D" config user.email t@t && g -C "$D" config user.name t \
        && g -C "$D" config commit.gpgsign false && g -C "$D" config maintenance.auto false && g -C "$D" remote add origin "$URL" || return 1   # no background maintenance: it wrote into the folder while the suite removed it
    echo base > "$D/old.txt"; commit B && g -C "$D" push -q origin main || return 1
}
scan() { # ROW: the scan in $D, pushing HEAD to refs/heads/feat (new on the remote); sets RC
    local row; row=$(printf %s "$1" | tr -c 'A-Za-z0-9._-' _); LOC=$(g -C "$D" rev-parse HEAD)
    rm -f "$STUB/calls"
    ( cd "$D" && printf 'refs/heads/feat %s refs/heads/feat 0000000000000000000000000000000000000000\n' "$LOC" | env -i PATH="$STUB:$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null \
        GIT_TERMINAL_PROMPT=0 TMPDIR="$W/tmp" sh "$HD/ggshield-prepush-scan" origin "$URL" ) > "$W/logs/$row.out" 2>&1 </dev/null
    RC=$?; }
said() { grep -q -- "$2" "$W/logs/$(printf %s "$1" | tr -c 'A-Za-z0-9._-' _).out"; }
notsaid() { ! said "$@"; }
passed() { [ "$RC" -eq 0 ]; }
refused() { [ "$RC" -ne 0 ]; }
refused_for() { refused && said "$1" "$2"; }
passed_for() { passed && said "$1" "$2"; }
exc() { mkdir -p "${UX%/*}"; printf '%s\n' "$1" > "$UX"; chmod 600 "$UX"; }   # the user-owned exceptions file (round 25b)
noexc() { rm -f "$UX" "$HX"; }

# A: a UTF-16 file holding a fake secret
noexc; fx a || { echo "fixture a failed" >&2; exit 2; }
nul "$D/secret.env" "API_KEY=FAKESECRET"; commit A; SHA_A=$(nulsha "$D/secret.env")
scan A1
row A1-UTF16-SECRET red-on-old "a UTF-16 file with a fake secret and no exception: refused, naming the path" refused_for A1 "secret.env.*NUL byte"
row A1b-NAMES-SHA red-on-old "the refusal prints the sha-256 to put in an exception line" said A1 "sha-256 $SHA_A"
row A1c-NO-CONTENT red-on-old "the refusal prints no content of the file (not the secret, not its UTF-16 bytes) and no hit for the stub" bash -c '! grep -qaE "FAKESECRET|F.A.K.E" "$1" && grep -q "NUL byte" "$1"' _ "$W/logs/A1.out"
# B: the same file with a matching exception
exc "secret.env $SHA_A"
scan B1
row B1-EXCEPTION-PASSES green-both "a NUL file with an exception line (path and sha-256 match): passes" passed
row B1b-SAYS-SO green-both "the pass is not silent about the exception: no NUL refusal in the output" notsaid B1 "NUL byte"
# C: wrong sha, wrong path, another file's sha
exc "secret.env 0000000000000000000000000000000000000000000000000000000000000000"; scan C1
row C1-WRONG-SHA red-on-old "an exception line with the right path and a wrong sha-256: refused" refused_for C1 "secret.env.*NUL byte"
exc "other.env $SHA_A"; scan C2
row C2-WRONG-PATH red-on-old "an exception line with the right sha-256 and another path: refused" refused_for C2 "secret.env.*NUL byte"
# D: a malformed or unsafe exception file fails closed
exc "secret.env"; scan D1
row D1-MALFORMED-EXCEPTIONS red-on-old "a malformed exception file: refused (fail closed), not read as 'no exceptions'" refused_for D1 "not .<path> <sha-256>"
exc "secret.env $SHA_A"; chmod 664 "$UX"; scan D2
row D2-GROUP-WRITABLE red-on-old "a group-writable user exception file: refused even though its line matches" refused_for D2 "group- or world-writable"
noexc
# E: a deleted NUL file passes; the remote already holds the NUL file (unscanned, pushed straight); only the deletion is sent
fx e; nul "$D/secret.env"; commit E1; g -C "$D" push -q origin main; g -C "$D" rm -q secret.env; commit E2
LOC=$(g -C "$D" rev-parse HEAD); REM=$(g -C "$D" rev-parse origin/main)
( cd "$D" && printf 'refs/heads/main %s refs/heads/main %s\n' "$LOC" "$REM" | env -i PATH="$STUB:$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null \
    GIT_TERMINAL_PROMPT=0 TMPDIR="$W/tmp" sh "$HD/ggshield-prepush-scan" origin "$URL" ) > "$W/logs/E1.out" 2>&1 </dev/null; RC=$?
row E1-DELETED-NUL-FILE green-both "a commit that deletes a NUL file adds nothing to scan: passes, no exception needed" passed
# F: the NUL file is already on the remote (history), the push adds only a text file: the check does not look at remote history
fx f; nul "$D/secret.env"; commit F1; g -C "$D" push -q origin main; echo more > "$D/new.txt"; commit F2
LOC=$(g -C "$D" rev-parse HEAD); REM=$(g -C "$D" rev-parse origin/main)
( cd "$D" && printf 'refs/heads/main %s refs/heads/main %s\n' "$LOC" "$REM" | env -i PATH="$STUB:$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null \
    GIT_TERMINAL_PROMPT=0 TMPDIR="$W/tmp" sh "$HD/ggshield-prepush-scan" origin "$URL" ) > "$W/logs/F1.out" 2>&1 </dev/null; RC=$?
row F1-REMOTE-HISTORY-NOT-CHECKED green-both "a NUL file the remote already holds is not checked: pushing a text file on top passes" passed
# F2: the same push to a new branch of a remote that holds the NUL file on main: only commits the remote lacks count
scan F2
row F2-NEW-BRANCH-REMOTE-HOLDS green-both "a new branch whose only new commit is F2 (the remote's main holds F1): passes" passed
# G: a text file is unaffected
fx g; echo "just plain text" > "$D/a.txt"; python3 -c 'open("'"$D"'/long.txt","wb").write(b"x"*79+b"\n"*30000)'; commit G; scan G1
row G1-TEXT green-both "a short and a long text file with no NUL: passes with no exception" passed
# H: a text file with a secret is still caught by the scan itself (the NUL rule adds, it does not replace)
fx h; echo FAKESECRET > "$D/t.txt"; commit H; scan H1
row H1-TEXT-SECRET-STILL-FOUND green-both "a text file with a fake secret: refused by the scan, as before" refused
# I: the exception is for the blob at that path: the same NUL content under a second path is refused
fx i; nul "$D/one.env"; cp "$D/one.env" "$D/two.env"; commit I; SHA_I=$(nulsha "$D/one.env"); exc "one.env $SHA_I"; scan I1
row I1-SECOND-PATH red-on-old "two paths hold the same NUL content, only one has an exception line: refused for the other, not for the first" bash -c '[ "$1" -ne 0 ] && grep -q "two.env.*NUL byte" "$2" && ! grep -q "one.env.*NUL byte" "$2"' _ "$RC" "$W/logs/I1.out"
noexc

# J (25b): known media pass with no exception, by magic bytes
mk() { python3 -c 'import sys; open(sys.argv[1],"wb").write(bytes.fromhex(sys.argv[2]) + b"\0\0\0\0" + b"\1\2\3" * 50)' "$1" "$2"; }
j=0
for spec in "PNG 89504e470d0a1a0a" "JPEG ffd8ffe0" "GIF87 474946383761" "GIF89 474946383961" "WEBP 52494646a00000005745425056503820" "ICO 00000100" "PDF 255044462d" "WOFF 774f4646" "WOFF2 774f4632"; do
    set -- $spec; fx j$j; mk "$D/m.bin" "$2"; commit J; scan J-$1
    row J-$1-MEDIA green-both "$1 magic bytes then a NUL, no exception: passes (known media)" passed
    j=$((j+1))
done
fx jn; mk "$D/photo.png" 4e4f545f504e47; commit JN; scan JN1
row JN1-PNG-NAMED-NOT-PNG red-on-old "a file named .png without PNG magic bytes and an early NUL: refused (media is told by magic, not by name)" refused_for JN1 "photo.png.*NUL byte"
fx jm; python3 -c 'open("'"$D"'/x.jks","wb").write(bytes.fromhex("feedfeed")+b"\0\0"*10); open("'"$D"'/y.db","wb").write(b"SQLite format 3\0"+b"\0"*20)'; commit JM; scan JM1
row JM1-KEYSTORE-SQLITE-REFUSED red-on-old "a JKS keystore and a SQLite file (early NUL, no media magic): still refused" bash -c '[ "$1" -ne 0 ] && grep -q "x.jks.*NUL byte" "$2" && grep -q "y.db.*NUL byte" "$2"' _ "$RC" "$W/logs/JM1.out"
# K (25b): the exception is read from the user file only; the root-owned one no longer clears a NUL file
fx k; nul "$D/secret.env"; commit K; SHA_K=$(nulsha "$D/secret.env"); noexc; printf '%s\n' "secret.env $SHA_K" > "$HX"; chmod 644 "$HX"; scan K1
row K1-ROOT-EXCEPTIONS-NOT-ACCEPTED red-on-old "the matching line only in the root-owned .exceptions (the size file): refused" refused_for K1 "secret.env.*NUL byte"
row K1b-MESSAGE-NAMES-FILE-AND-LINE red-on-old "the refusal names the user's exceptions file and the line to add (path, sha-256), and no content" bash -c 'grep -q "add the line .secret.env '"$SHA_K"'. to $1" "$2" && ! grep -qaE "FAKESECRET|F.A.K.E" "$2"' _ "$UX" "$W/logs/K1.out"
noexc
# L (25b): the user file must be a plain file of the user's, not a symlink
fx l; nul "$D/secret.env"; commit L; SHA_L=$(nulsha "$D/secret.env"); noexc; mkdir -p "${UX%/*}"; printf '%s\n' "secret.env $SHA_L" > "$W/elsewhere"; chmod 600 "$W/elsewhere"; ln -s "$W/elsewhere" "$UX"; scan L1
row L1-SYMLINK red-on-old "the user exception file is a symlink to a file whose line matches: refused" refused_for L1 "symbolic link"
rm -f "$UX"; exc "secret.env $SHA_L"; scan L2
row L2-OWN-FILE-PASSES green-both "the same line in a regular user-owned 0600 file: passes" passed
noexc
# M (35): a NUL byte only AFTER the first 8000 bytes. git calls the file text and ggshield sends it with each NUL replaced by 0x1a (measured 24 Dec 2026 on ggshield
# 1.57.0), so an ASCII secret there is found, but a UTF-16 one has 0x1a between its letters, is not found, and the push passed. So a NUL anywhere is refused.
late() { python3 -c 'import sys; open(sys.argv[1],"wb").write((b"x"*79+b"\n")*int(sys.argv[3]) + (b"\0\nFAKESECRET\n" if sys.argv[2]=="ascii" else "FAKESECRET\n".encode("utf-16-le")))' "$1" "$2" "${3:-101}"; }
fx m2; late "$D/late.txt" utf16; commit M2; SHA_M=$(nulsha "$D/late.txt"); scan M2
row M2-LATE-NUL-UTF16 red-on-old "8080 bytes of ASCII, then a fake secret in UTF-16: refused, naming path, sha-256 and that the NUL is after the first 8000 bytes" refused_for M2 "late.txt (sha-256 $SHA_M) has a NUL byte after its first 8000 bytes"
exc "late.txt $SHA_M"; scan M3
row M3-LATE-NUL-EXCEPTION green-both "the same file with its exception line: passes" passed
fx m1; late "$D/late.txt" ascii; commit M1; exc "late.txt $(nulsha "$D/late.txt")"; scan M1
row M1-LISTED-LATE-NUL-STILL-SCANNED green-both "a listed file with a late NUL then a fake secret in ASCII: ggshield still gets the file, so the scan refuses it" refused
noexc
for spec in "PDF 255044462d312e370a" "GIF 474946383961"; do
    set -- $spec; fx "m5$1"; late "$D/body" utf16; python3 -c 'import sys; b=open(sys.argv[1],"rb").read(); open(sys.argv[2],"wb").write(bytes.fromhex(sys.argv[3])+b)' "$D/body" "$D/notes.txt" "$2"; rm "$D/body"; commit M5; scan "M5-$1"
    row "M5-$1-TEXT-WITH-MEDIA-START" red-on-old "text that starts with the $1 magic bytes, its first NUL after 8000 bytes, then a fake secret in UTF-16: refused (real media have a NUL early)" refused_for "M5-$1" "notes.txt.*NUL byte after its first 8000 bytes"
done
# the scan's helpers read a blob in 1 MiB pieces: a NUL in the 8001st byte, in a later piece, and as the very last byte are all seen
pre() { ( cd "$D" && env -i PATH="$GITPATH" HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null timeout 90 python3 -I -B "$HD/ggshield-precheck.py" HEAD ) > "$W/logs/$1.out" 2>&1 </dev/null; RC=$?; }
fx m4; python3 -c 'import sys
d=sys.argv[1]; w=lambda n,b: open(d+"/"+n,"wb").write(b)
w("at7999.bin",b"x"*7999+b"\0"); w("at8000.bin",b"x"*8000+b"\0"); w("big.bin",b"x"*3000000+b"\0"+b"y"*2000000); w("last.bin",b"x"*2500000+b"\0"); w("none.txt",b"x"*3000000)' "$D"; commit M4; pre M4
row M4-NUL-POSITIONS red-on-old "first NUL at offset 7999 (early), 8000 (late), 3000000 and the last byte: all four refused, a 3 MB file with none is not" bash -c '[ "$1" -eq 1 ] && grep -q "at7999.bin.*in its first 8000" "$2" && grep -q "at8000.bin.*after its first 8000" "$2" && grep -q "^ggshield: big.bin.*after" "$2" && grep -q "^ggshield: last.bin.*after" "$2" && grep -q "4 file(s) hold a NUL" "$2" && ! grep -q none.txt "$2"' _ "$RC" "$W/logs/M4.out"
row M4b-SHA-OF-BIG red-on-old "the sha-256 printed for a file read in pieces is that of the whole file" said M4 "big.bin (sha-256 $(nulsha "$D/big.bin"))"
# O (35): the refusal for a user file with another owner says whose it must be, not "root when installed"; the size file keeps its wording
own() { python3 -I -B -c 'import importlib.util as u,sys,os
s=u.spec_from_file_location("o",sys.argv[1]); m=u.module_from_spec(s); s.loader.exec_module(m); m.read_exceptions(sys.argv[2],os.getuid()+1,*sys.argv[3:])' "$HD/ggshield-oversize.py" "$@" 2>&1; }
exc "a $SHA_A"
row O1-USER-WORDING red-on-old "a user exceptions file with another owner: refused, without 'root when installed'" bash -c '! printf %s "$1" | grep -q root && printf %s "$1" | grep -q "is not owned by uid [0-9]* (you, the user who pushes)"' _ "$(own "$UX" "you, the user who pushes")"
row O2-ROOT-WORDING green-both "the size exceptions file keeps '(root when installed)'" bash -c 'printf %s "$1" | grep -q "(root when installed)"' _ "$(own "$UX")"
row O3-PRECHECK-SAYS-WHOSE red-on-old "the pre-check asks for the user wording" grep -q 'os.getuid(), "you, the user who pushes")' "$HD/ggshield-precheck.py"
noexc
# P (35): thousands of files in one push: the list handed to git cat-file must not fill a pipe and hang (the round 25 code did)
fx p; python3 -c 'import sys
for i in range(6000): open(sys.argv[1]+"/f%d.txt"%i,"w").write("line %d\n"%i*20)
open(sys.argv[1]+"/z.env","wb").write("K=1".encode("utf-16"))' "$D"; commit P
pre P1
row P1-6000-FILES red-on-old "6000 text files and one UTF-16 file in one commit: the check ends within 90 s and refuses only for the UTF-16 file" bash -c '[ "$1" -eq 1 ] && grep -q "z.env.*NUL byte" "$2" && grep -q "1 file(s) hold a NUL" "$2"' _ "$RC" "$W/logs/P1.out"
echo "== $V: $pass PASS $fail FAIL"
[ "$fail" -eq 0 ]
