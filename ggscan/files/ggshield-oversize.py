#!/usr/bin/env python3
"""ggshield-oversize.py: refuse a push that holds a file ggshield skipped for size, unless a reviewed exception names that file.

    python3 -I ggshield-oversize.py JUDGE_STDERR_FILE RANGE

Called by the machine-wide pre-push hook (beside it) when the shared judge, ggshield-judge.py, said "skipped" for RANGE:
ggshield (1.56.1 and 1.57.0 alike) leaves a document too large for it to scan unscanned, exits 0 and says so only on stderr. Security's ruling (24/25 Nov 2026,
runcove-0cn27.124): such a file is refused for good, never re-scanned in pieces and never let through by a raised limit. The only way
through is a reviewed exception: one line per file, `<path> <sha-256>`, in the root-owned file beside the hook folder
(<hook folder>.exceptions, installed: /usr/local/libexec/ggshield-git-hooks.exceptions; format also in the header of ggshield-prepush-scan).
<path> is the repo-relative path git holds, written exactly as git prints it; <sha-256> is the sha-256 of the file's content as committed
(`git cat-file blob <commit>:<path> | shasum -a 256`). Same path with another content, or the content under another path or another spelling
of the path (./x, x/../x, /x), is not an exception.

Every ggshield call (the judge's and this helper's) gets --config-path <this directory>/empty.yaml, so a repo's own
.gitguardian.yaml (ignored_paths, ignored_detectors) cannot switch the scan off.

Exit 0 only when ALL of these hold; anything else exits 1 (the push is refused):
  * `ggshield --version` reports exactly 1.57.0 (PINNED_VERSION);
  * the judge's stderr (JUDGE_STDERR_FILE) holds no problem but the skipped files: no error line, no failed scan;
  * a second `ggshield secret scan commit-range` of RANGE exits 0 and every file it skips is skipped for size
    ("Skipped commit://<sha>/<path>: content is over N bytes"), as many as the judge counted;
  * the exception file (read only now, and only when a file was skipped) is absent, or is a regular file, not a symbolic link, owned by the
    owner of the hook folder (root when installed), not group- or world-writable, and every line of it is `<path> <sha-256>`;
  * every skipped file is either deleted by its commit (a deletion adds nothing to scan) or has an exception line with its path and the
    sha-256 of its content in that commit;
  * no commit has more than MAX_SKIPPED_PER_COMMIT (3) files skipped for size: the judge names at most three, so with more the names it
    prints cannot show that the files it left without a result are the skipped ones (r21).
A refusal names the file, the commit and the sha-256 to put in a reviewed exception line.
"""
import hashlib
import os
import re
import stat
import subprocess
import sys

ANSI = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]|\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)|\x1b[@-Z\\-_]")
# the judge's stderr lines for a scan whose only problem is skipped files (label "ggshield")
JUDGE_SKIP = re.compile(r"^ggshield: ggshield skipped ([0-9]+) file\(s\) \(.*\), so they were not scanned$")
# r20: main's judge also compares each commit's file results with the documents ggshield sends, so a file ggshield skipped for size
# (it is not sent, so it has no result) adds one such line per commit. It is accepted only when it says exactly what the skips explain
# (see check_judge_results): no result "not for a document sent", the files sent without a result being the skipped ones, by name.
JUDGE_RESULTS = re.compile(r"^ggshield: the scan of commit ([0-9a-f]{40}|[0-9a-f]{64}) has ([0-9]+) file result\(s\) for the ([0-9]+) "
                           r"document\(s\) ggshield sends: ([0-9]+) sent without a result( \(.*\))?, ([0-9]+) result\(s\) not for a document "
                           r"sent; the reply may cover fewer files than were sent$")
JUDGE_OK_LINES = (
    re.compile(r"^ggshield: error kinds reported: none named$"),
    re.compile(r"^ggshield: the [0-9]+ commit\(s\) of .* were not all scanned: not a pass, and a re-run skips the same file$"),
)
# "Skipped commit://<sha>/<path>: content is over N bytes" (N is set by the GitGuardian server and can change), with or without a debug-log prefix
SIZE_SKIP = re.compile(r"^(?:\S+ \S+ \S+ \[[A-Z]\]\s+(?:\S+:\d+\s+)?)?Skipped commit://([0-9a-f]{40}|[0-9a-f]{64})/(.+): "
                       r"content is over [0-9,]+ bytes$")
ANY_SKIP = re.compile(r"^(?:\S+ \S+ \S+ \[[A-Z]\]\s+(?:\S+:\d+\s+)?)?Skipped \S")
# the exception file is a few lines; anything bigger is not one
MAX_EXCEPTIONS = 1048576
LINE = re.compile(r"^([^\s\x00-\x1f\x7f](?:[^\x00-\x1f\x7f]*[^\s\x00-\x1f\x7f])?) ([0-9a-f]{64})$")
# A ggshield upgrade could add a silent filter (a skipped or excluded path), so a new version needs a re-read of this
# helper and the judge before it is let through.
PINNED_VERSION = "1.57.0"
MAX_SKIPPED_PER_COMMIT = 3   # the judge's "sent without a result" line names at most three files (sorted)
DROPPED_ENV = ("GITGUARDIAN_EXIT_ZERO", "GITGUARDIAN_FAIL_ON_SERVER_ERROR", "GITGUARDIAN_DOTENV_PATH", "GG_MAX_DOC_SIZE")
HERE = os.path.dirname(os.path.realpath(__file__))
CONFIG = os.path.join(HERE, "empty.yaml")
# beside the hook folder, in the folder that holds it (root-owned and closed to the user, which install.sh checks for the hook folder)
EXCEPTIONS = HERE + ".exceptions"


def say(msg):
    print("ggshield: " + msg, file=sys.stderr, flush=True)


def refuse(why):
    say(why + ", so the push is refused")
    sys.exit(1)


def clean(s):
    return "".join(c if c.isprintable() else "?" for c in str(s))


def require_pinned_version():
    """Refuses unless `ggshield --version` reports exactly PINNED_VERSION."""
    try:
        p = subprocess.run(["ggshield", "--version"], stdin=subprocess.DEVNULL, capture_output=True, timeout=60)
    except (OSError, subprocess.TimeoutExpired) as e:
        refuse("cannot read ggshield's version (" + type(e).__name__ + ")")
    out = ANSI.sub("", p.stdout.decode("utf-8", "replace")).strip()
    if p.returncode != 0 or out != "ggshield, version " + PINNED_VERSION:
        refuse("ggshield reports '" + clean(out or "nothing") + "', not version " + PINNED_VERSION + ", and the listing of the files skipped for size "
               "is only proven for that one")


def judge_skipped_count(path):
    """How many files the judge says were skipped, when that is the only problem it reported; else refuses."""
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            lines = [ANSI.sub("", ln).strip() for ln in f.read().splitlines()]
    except OSError:
        refuse("the scan's own report cannot be read")
    n, results = None, []
    for ln in (x for x in lines if x):
        m = JUDGE_SKIP.match(ln)
        r = JUDGE_RESULTS.match(ln)
        if m and n is None:
            n = int(m.group(1))
        elif r:
            results.append(r.groups())
        elif not any(p.match(ln) for p in JUDGE_OK_LINES):
            refuse("the scan was incomplete for more than a skipped file")
    if not n:
        refuse("the scan was incomplete and its report names no skipped file")
    return n, results


def check_judge_results(results, docs):
    """Refuses unless the judge's "file results" lines are exactly what the skipped files explain: for every commit with skipped files one line
    that says no result was for a document not sent, that as many documents were sent without a result as files were skipped there, and (the
    judge names at most three, as repr(path)[:80], sorted) names exactly those files; and no line for any other commit."""
    skipped = {}
    for sha, path in docs:
        skipped.setdefault(sha, set()).add(path)
    seen = set()
    for sha, got, want, short, names, extra in results:
        if sha in seen or sha not in skipped:
            refuse("the scan's report lists a file result mismatch the skipped files do not explain")
        seen.add(sha)
        paths = skipped[sha]
        expect = " (" + ", ".join(repr(p)[:80] for p in sorted(paths)[:3]) + ")"
        if int(extra) != 0 or int(short) != len(paths) or int(want) != int(got) + int(short) or names != expect:
            refuse("the scan's report lists a file result mismatch the skipped files do not explain")
    if seen != set(skipped):
        refuse("the scan's report does not show every skipped file as sent without a result")


def check_few_per_commit(docs):
    """Refuses when one commit has more than MAX_SKIPPED_PER_COMMIT files skipped for size (r21): the judge's "sent without a result" line
    names at most three of them, so a longer list is not proven to be the skipped files and nothing else."""
    per = {}
    for sha, _ in docs:
        per[sha] = per.get(sha, 0) + 1
    for sha, k in per.items():
        if k > MAX_SKIPPED_PER_COMMIT:
            refuse("commit " + sha[:12] + " has " + str(k) + " files skipped for size, more than the " + str(MAX_SKIPPED_PER_COMMIT) +
                   " the scan's report can name: split the commit so each has at most " + str(MAX_SKIPPED_PER_COMMIT))


def skipped_documents(rng, n):
    """[(commit, path)] ggshield skips for size in RANGE, from a second run of its scan; refuses unless that run is
    clean otherwise and skips exactly n files, every one for size."""
    env = dict(os.environ)
    env["GITGUARDIAN_DONT_LOAD_ENV"] = "1"
    for k in DROPPED_ENV:
        env.pop(k, None)
    try:
        p = subprocess.run(["ggshield", "--config-path", CONFIG, "secret", "scan", "--json", "commit-range", rng],
                           stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, env=env,
                           timeout=600)
    except (OSError, subprocess.TimeoutExpired) as e:
        refuse("cannot list the skipped files (" + type(e).__name__ + ")")
    if p.returncode != 0:
        refuse("the second scan that lists the skipped files exited " + str(p.returncode))
    skipped, docs = 0, []
    for ln in (ANSI.sub("", x).strip() for x in p.stderr.decode("utf-8", "replace").splitlines()):
        if not ANY_SKIP.match(ln):
            continue
        skipped += 1
        m = SIZE_SKIP.match(ln)
        if not m:
            refuse("a file was skipped for a reason other than size")
        if (m.group(1), m.group(2)) not in docs:
            docs.append((m.group(1), m.group(2)))
    if skipped != n:
        refuse("the skipped files listed (" + str(skipped) + ") are not the " + str(n) + " the scan counted")
    return docs


def git(*args, cwd=None, env=None, check=True):
    return subprocess.run(["git", *args], cwd=cwd, env=env, stdin=subprocess.DEVNULL, capture_output=True, check=check)


def read_blob(sha, path):
    """The file's content in that commit, or None when the commit deletes it (a deletion adds nothing to scan).
    Any other failure to read it refuses."""
    spec = sha + ":" + path
    try:
        if git("cat-file", "-e", spec, check=False).returncode == 0:
            return git("cat-file", "blob", spec).stdout
        out = git("--literal-pathspecs", "diff-tree", "--no-commit-id", "--name-status", "-r", "-m", "--root", sha,
                  "--", path).stdout.decode("utf-8", "replace").splitlines()
    except (OSError, subprocess.CalledProcessError):
        refuse("cannot read " + clean(path) + " in " + sha[:12] + " from git")
    if out and all(ln.startswith("D\t") for ln in out):
        return None
    refuse(clean(path) + " is not in " + sha[:12] + " and that commit does not delete it")


def read_exceptions(path, want_uid, whose="root when installed"):
    """{(path, sha-256)} from the exception file; an absent file holds none. Refuses (exit 1) when the file is a symbolic link or not a
    regular file, is not owned by want_uid (named in the refusal as WHOSE), is group- or world-writable, is not UTF-8 text of lines `<path> <sha-256>` (no blank line,
    comment or other form), or changes between the checks and the read."""
    try:
        st = os.lstat(path)
    except FileNotFoundError:
        return set()
    except OSError as e:
        refuse("cannot look at the exception file " + clean(path) + " (" + type(e).__name__ + ")")
    if stat.S_ISLNK(st.st_mode):
        refuse("the exception file " + clean(path) + " is a symbolic link")
    if not stat.S_ISREG(st.st_mode):
        refuse("the exception file " + clean(path) + " is not a regular file")
    if st.st_uid != want_uid:
        refuse("the exception file " + clean(path) + " is not owned by uid " + str(want_uid) + " (" + whose + ")")
    if st.st_mode & 0o022:
        refuse("the exception file " + clean(path) + " is group- or world-writable")
    if st.st_size > MAX_EXCEPTIONS:
        refuse("the exception file " + clean(path) + " is over " + str(MAX_EXCEPTIONS) + " bytes")
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        try:
            fst = os.fstat(fd)
            if (fst.st_dev, fst.st_ino) != (st.st_dev, st.st_ino):
                refuse("the exception file " + clean(path) + " changed while it was read")
            data = os.read(fd, MAX_EXCEPTIONS + 1)
        finally:
            os.close(fd)
    except OSError as e:
        refuse("cannot read the exception file " + clean(path) + " (" + type(e).__name__ + ")")
    if len(data) > MAX_EXCEPTIONS:
        refuse("the exception file " + clean(path) + " is over " + str(MAX_EXCEPTIONS) + " bytes")
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError:
        refuse("the exception file " + clean(path) + " is not UTF-8 text")
    allowed = set()
    lines = text.split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    for n, ln in enumerate(lines, 1):
        m = LINE.match(ln)
        if not m:
            refuse("line " + str(n) + " of " + clean(path) + " is not `<path> <sha-256>` (one space, 64 lower-case hex digits)")
        p, h = m.group(1), m.group(2)
        allowed.add((p, h))
    return allowed


def main(argv):
    if len(argv) != 2:
        refuse("usage: ggshield-oversize.py JUDGE_STDERR_FILE RANGE")
    errfile, rng = argv
    require_pinned_version()
    n, results = judge_skipped_count(errfile)
    docs = skipped_documents(rng, n)
    check_judge_results(results, docs)
    check_few_per_commit(docs)
    allowed = None
    refused = 0
    for sha, path in docs:
        blob = read_blob(sha, path)
        if blob is None:
            say(clean(path) + " in " + sha[:12] + " is deleted there, nothing to scan")
            continue
        if allowed is None:
            allowed = read_exceptions(EXCEPTIONS, os.stat(HERE).st_uid)
        digest = hashlib.sha256(blob).hexdigest()
        if (path, digest) in allowed:
            say(clean(path) + " in " + sha[:12] + " was skipped for size and is not scanned: it has a reviewed exception (sha-256 " + digest + ")")
            continue
        refused += 1
        say(clean(path) + " in " + sha[:12] + " (sha-256 " + digest + ") was skipped by ggshield as too large for it to scan and has no reviewed "
            "exception in " + clean(EXCEPTIONS) + " (a line `<path> <sha-256>`)")
    if refused:
        refuse(str(refused) + " file(s) skipped for size without a reviewed exception")
    say("every file skipped for size is deleted there or has a reviewed exception")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except SystemExit:
        raise
    except BaseException as e:
        refuse("the oversize check failed (" + type(e).__name__ + ")")
