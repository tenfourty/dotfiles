#!/usr/bin/env python3
"""ggshield-precheck.py: refuse a push range the secret scan cannot read in full.

    python3 -I ggshield-precheck.py RANGE

Called by the machine-wide pre-push hook (beside it) before each scan of RANGE (one string of rev-list words, as the
judge takes it). Exit 0 only when every commit of RANGE passes both checks; anything else exits 1 (push refused).
  * every path a commit adds or changes (git diff-tree -z -r --root -m per commit, so nothing is quoted or
    reinterpreted; for a merge only a path that differs from EVERY parent counts, see main()) is valid UTF-8: ggshield drops a path that is not, and the judge then reads the scan as clean;
  * no blob a commit adds or changes is a Git LFS pointer: git-lfs uploads the object the pointer names from its own
    pre-push, and no scan reads it. Refusing the pointer was judged simpler and sounder than scanning LFS objects
    (which are outside git, can be huge, and need the LFS store). A repo that uses LFS cannot push through this hook.
  * no path git calls binary (numstat shows `-` for both counts) holds a blob with no NUL byte in its first 8000 bytes:
    a `.gitattributes` line such as `*.txt -diff` or `binary` makes git (so ggshield) show "Binary files differ" and
    send nothing, which would turn the scan off for that path. A path with a real NUL (UTF-16 files such as an `.env`,
    keystores, images) is a real binary and is NOT scanned: ggshield never sends one (a known limit, not fixed).
  * no added or changed path is one ggshield silently drops: ggshield always adds its built-in IGNORED_DEFAULT_WILDCARDS
    to the exclusions (a config file cannot turn that off) and a dropped path is never sent, so the judge would read the
    push as clean. Such a path (any vendor/, vendors/, node_modules/, .venv/, .eggs/ ... directory, *.sops, *.xib ...) is
    refused with its name; see IGNORED_DEFAULT_WILDCARDS below.
  * no textconv driver is configured in the repo's own config (any scope but global or system, includes and GIT_CONFIG_* env followed; a global or system one
    is ignored by ggshield): ggshield's `git show` applies a textconv driver that a .gitattributes line names, which
    can turn a file's content into anything, so the scan would read what the filter prints and not the file.
This check only gives the readable refusal: the hook also exports GIT_LFS_SKIP_PUSH=1 for the repo's own pre-push, so
git-lfs uploads nothing through the hook whatever pointer form or range it would read.
The hook sets GIT_NO_REPLACE_OBJECTS, which this inherits. Written for ggshield 1.56.1 and 1.57.0 (see the hook's header).
"""
import re
import subprocess
import sys

LFS_PREFIXES = (b"version https://git-lfs.github.com/spec/v1", b"version https://hawser.github.com/spec/v1",
                b"version http://git-media.io/v/2")
# This precheck has no version pin, so the list must hold for any ggshield that might run: it is the UNION of the
# IGNORED_DEFAULT_WILDCARDS of every version the hook is tested against (1.56.1 and 1.57.0). Last checked against 1.57.0
# (25 Nov 2026, ggshield/cmd/secret/scan/secret_scan_common_options.py), which stopped ignoring "**/*.sops" (upstream commit
# 435ab865). That entry is kept ON PURPOSE: 1.56.1 still drops *.sops, and refusing them costs little. The other 13 entries are
# identical in 1.56.1 and 1.57.0 (the same list is in 1.46.0 and 1.52.1). Always merged into the exclusions by the --exclude callback.
IGNORED_DEFAULT_WILDCARDS = (
    "**/.git/*/**/*", "**/.pytest_cache/**/*", "**/.mypy_cache/**/*", "**/.venv/**/*", "**/.eggs/**/*",
    "**/.eggs-info/**/*", "**/vendor/**/*", "**/vendors/**/*", "**/node_modules/**/*", "top-1000.txt*",
    "**/*.storyboard*", "**/*.xib", "**/*.mdx*", "**/*.sops",
)


def _ggshield_regex(pattern):
    """ggshield's own translation (ggshield/core/filter.py translate_user_pattern, same code in 1.56.1 and 1.57.0)."""
    pattern = "".join("\\" + c if c in set(".^$+*?{}()[]\\|") else c for c in pattern)
    if pattern[-1] != "/":
        pattern += "$"
    if pattern[0] == "/":
        pattern = "^" + pattern[1:]
    else:
        pattern = "(^|/)" + pattern
    pattern = re.sub(r"\\\*\\\*/", "([^/]+/)*", pattern)
    pattern = re.sub(r"\\\*", "([^/]+)", pattern)
    return re.compile(pattern)


IGNORED_REGEXES = [_ggshield_regex(w) for w in IGNORED_DEFAULT_WILDCARDS]
POINTER_MAX = 1024  # the LFS spec keeps a pointer under 1024 bytes
PLAIN = (b"100644", b"100755")
REGULAR = (b"100644", b"100755", b"120000")  # 120000: git-lfs also reads a pointer stored as a symlink blob


def say(msg):
    print("ggshield: " + msg, file=sys.stderr, flush=True)


def refuse(why):
    say(why + ", so the push is refused")
    sys.exit(1)


def shown(b):
    return "".join(c if c.isprintable() else "?" for c in b.decode("utf-8", "backslashreplace"))


def git(*args, data=None):
    try:
        p = subprocess.run(["git", *args], input=data, stdin=None if data is not None else subprocess.DEVNULL,
                           capture_output=True)
    except OSError:
        refuse("git cannot be run to read the pushed commits")
    if p.returncode != 0:
        refuse("git " + args[0] + " failed (exit " + str(p.returncode) + ") reading the pushed commits")
    return p.stdout


def textconv():
    """Refuses when the repo's own config (not global or system, which ggshield ignores) sets a diff textconv driver."""
    try:
        p = subprocess.run(["git", "config", "--show-scope", "--includes", "-z", "--get-regexp",
                            r"^diff\..*\.textconv$"], stdin=subprocess.DEVNULL, capture_output=True)
    except OSError:
        refuse("git cannot be run to read the repo's config")
    if p.returncode not in (0, 1):
        refuse("git config failed (exit " + str(p.returncode) + ") reading the repo's config")
    toks = p.stdout.split(b"\0")  # -z with --show-scope: scope NUL "key\nvalue" NUL, repeated
    if toks and toks[-1] == b"":
        toks.pop()
    if len(toks) % 2:
        refuse("git config printed a list of diff textconv drivers that cannot be read")
    for scope, kv in zip(toks[0::2], toks[1::2]):
        if scope not in (b"global", b"system"):  # fail closed: local, worktree, command, or a scope git adds later
            refuse("the repo's own git config (" + shown(scope) + " scope) sets a diff textconv driver (" +
                   shown(kv.split(b"\n", 1)[0]) + "): ggshield's git show would apply it to the files it scans")


def hidden_binary(commits, pairs):
    """Refuses a path git calls binary (numstat `-	-`) whose blob has no NUL in its first 8000 bytes."""
    raw = git("diff-tree", "--stdin", "-z", "-r", "--root", "-m", "--no-renames", "--no-commit-id", "--numstat",
              "--no-ext-diff", "--no-color", "--no-textconv", data=b"\n".join(commits) + b"\n")
    toks = raw.split(b"\0")
    if toks and toks[-1] == b"":
        toks.pop()
    binpaths = set()
    for t in toks:
        f = t.split(b"\t", 2)
        if len(f) != 3:
            refuse("cannot read git's numstat of the changed paths")
        if f[0] == b"-" and f[1] == b"-":
            binpaths.add(f[2])
    todo = sorted({sha for sha, path in pairs if path in binpaths})
    if not todo:
        return
    try:
        p = subprocess.Popen(["git", "cat-file", "--batch"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                             stderr=subprocess.DEVNULL)
        p.stdin.write("\n".join(todo).encode() + b"\n")
        p.stdin.close()
        for sha in todo:
            f = p.stdout.readline().split()
            if len(f) != 3 or not f[2].isdigit():
                refuse("cannot read a file git calls binary")
            n = int(f[2])
            head = p.stdout.read(min(n, 8000))
            left = n - len(head)
            while left > 0:
                chunk = p.stdout.read(min(left, 1 << 20))
                if not chunk:
                    refuse("cannot read a file git calls binary")
                left -= len(chunk)
            p.stdout.read(1)
            if b"\0" not in head:
                refuse("the push adds a file git treats as binary (a `.gitattributes` -diff or binary line) that has "
                       "no NUL byte (" + shown(next(path for s2, path in pairs if s2 == sha)) + "), which ggshield "
                       "would not scan")
        p.wait()
    except OSError:
        refuse("git cannot be run to read the pushed files")


def main(argv):
    if len(argv) != 1 or not argv[0].split():
        refuse("usage: ggshield-precheck.py RANGE")
    nparents = {}
    for line in git("rev-list", "--parents", *argv[0].split(), "--").splitlines():
        f = line.split()
        nparents[f[0].decode("ascii", "replace")] = max(1, len(f) - 1)  # a root commit has one diff, against nothing
    commits = [c.encode() for c in nparents]
    if not commits:
        return 0
    # No --no-commit-id: with -m git prints one diff per parent of a merge, each led by the commit's sha, and the
    # sha is how the diffs are told apart. A path counts as added or changed by a merge only when ALL its parents'
    # diffs list it with the same mode and blob (a path already in one parent is that parent's, which is either on
    # the remote or in this range and checked as its own commit); a path new to every parent is still checked.
    raw = git("diff-tree", "--stdin", "-z", "-r", "--root", "-m", "--no-renames", "--raw",
              "--no-ext-diff", "--no-color", data=b"\n".join(commits) + b"\n")
    toks = raw.split(b"\0")
    if toks and toks[-1] == b"":
        toks.pop()
    seen, cur, i = {}, None, 0
    while i < len(toks):
        if not toks[i].startswith(b":"):  # a commit's header: its sha
            cur = toks[i].decode("ascii", "replace")
            if cur not in nparents:
                refuse("cannot read git's list of changed paths")
            i += 1
            continue
        meta = toks[i].split(b" ")
        if cur is None or len(meta) != 5 or i + 1 >= len(toks):
            refuse("cannot read git's list of changed paths")
        key = (cur, toks[i + 1], meta[1], meta[3].decode("ascii", "replace"))  # status is not part of the key: A against one parent and M against another is the same result
        i += 2
        seen[key] = seen.get(key, 0) + 1
    blobs, pairs, bad, dropped = {}, [], [], []
    for (cur, path, mode, sha), n in seen.items():
        if n < nparents[cur]:
            continue  # unchanged against at least one parent (a tree that lists an entry twice only raises n: that fails closed)
        status = b"D" if mode == b"000000" else b"X"  # a deletion has destination mode 000000
        try:
            path.decode("utf-8")
        except UnicodeDecodeError:
            bad.append(path)
            continue
        if status != b"D" and any(r.search(path.decode("utf-8")) for r in IGNORED_REGEXES):
            dropped.append(path)
        if status != b"D" and mode in REGULAR:
            blobs.setdefault(sha, path)
        if status != b"D" and mode in PLAIN:
            pairs.append((sha, path))
    if bad:
        refuse("the push adds " + str(len(bad)) + " path(s) that are not valid UTF-8 (first: " + shown(bad[0]) +
               "), which ggshield would drop unscanned")
    if dropped:
        refuse("the push adds " + str(len(dropped)) + " path(s) that ggshield always skips unscanned (its built-in "
               "ignore list: vendor/, vendors/, node_modules/, .venv/, .eggs/, .pytest_cache/, .mypy_cache/ "
               "directories, *.sops, *.xib, *.storyboard*, *.mdx*, top-1000.txt*) (first: " + shown(dropped[0]) + ")")
    textconv()
    hidden_binary(commits, pairs)
    if not blobs:
        return 0
    shas = list(blobs)
    heads = git("cat-file", "--batch-check", data="\n".join(shas).encode() + b"\n").splitlines()
    if len(heads) != len(shas):
        refuse("cannot read the sizes of the pushed files")
    small = []
    for sha, h in zip(shas, heads):
        f = h.split()
        if len(f) != 3 or f[1] != b"blob" or not f[2].isdigit():
            refuse("cannot read the type of a pushed file")
        if int(f[2]) < POINTER_MAX:
            small.append(sha)
    if small:
        out = git("cat-file", "--batch", data="\n".join(small).encode() + b"\n")
        pos = 0
        for sha in small:
            nl = out.index(b"\n", pos)
            f = out[pos:nl].split()
            if len(f) != 3 or not f[2].isdigit():
                refuse("cannot read a pushed file")
            n = int(f[2])
            body = out[nl + 1:nl + 1 + n]
            pos = nl + 1 + n + 1
            if body.lstrip(b" \t\r\n").startswith(LFS_PREFIXES):  # git-lfs tolerates leading whitespace
                refuse("the push adds a Git LFS pointer (" + shown(blobs[sha]) + "): git-lfs would upload the object "
                       "it names unscanned")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except SystemExit:
        raise
    except BaseException as e:
        refuse("the pre-check failed (" + type(e).__name__ + ")")
