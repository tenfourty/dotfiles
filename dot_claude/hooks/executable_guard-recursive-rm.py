#!/usr/bin/env python3
"""PreToolUse guard for Bash: refuse a recursive rm unless it is one plain
`rm` whose every path is inside /tmp/qd-scratch/ (Jeremy, 3 Nov 2026: narrow
the old deny rules Bash(rm -r:*), Bash(rm -rf:*), Bash(rm -fr:*) to allow that
one scratch root). Anything it cannot parse with certainty is refused.

Also allowed (Jeremy, 17 Nov 2026, matching his 17 Nov delete rule): one plain
`rm` of exactly one absolute path that is a build folder named `target` or
`target-gate` inside a worktree under ~/repos/<name>-worktrees/<worktree>/. The
folder must be a real directory, not a symlink, with no symlinked part (mbx's
managed targets are links: those go through `mbx clean`). Undo: restore
guard-recursive-rm.py.bak-20261117 beside this file.

Also allowed (Jeremy, 17 Nov 2026, answer (a) to d_01M7NA4QJY9VQVHDW62TJ2G4S7):
one plain `rm` of exactly one path that is an ended session's scratch folder,
/private/tmp/claude-<this uid>/<slug>/<session id> (or the same under /tmp).
Refused if it is the calling session's own folder or the session is running:
a live process in ~/.claude/sessions has that id, a transcript of it changed
in the last 30 minutes, or any process of this user has a file or its working
directory inside the folder. Any check that cannot be made refuses. Undo:
restore guard-recursive-rm.py.bak-20261117b beside this file.

Also allowed (Jeremy, 22 Nov 2026, answers 1a and 2a in #hq-jeremys-mac
p1795251626175419, m_01M812JFNGCJFXNAGV5DB9Q5N4): one plain `rm` of exactly one
absolute path that is either
 (1a) a folder at any depth inside the jeremys-mac office's quarterdeck state
      folder (~/.local/state/quarterdeck/jeremys-mac/), but not that folder
      itself and nothing at or under its handoffs/ or decisions/; or
 (2a) a real Rust build folder (it holds cargo's CACHEDIR.TAG signature or a
      .rustc_info.json, and no .git) at any depth under a worktree root
      ~/repos/<name>-worktrees/, including one beside the worktrees.
Either must be a real directory with no symlinked part (mbx's managed targets
are links and still go only through `mbx clean`), and no process of this user
may have a file or its working directory inside it. Any check that cannot be
made refuses. Undo: restore guard-recursive-rm.py.bak-20261122 beside this file.

Also allowed (Jeremy, 25 Dec 2026, #hq-runcove-pmo p1798187957922899): one plain
`rm` of exactly one folder INSIDE a session's scratchpad in Claude Code's newer
layout, /private/tmp/claude-<this uid>/s/<number>/scratchpad/<folder> at any
depth (or the same under /tmp). Never the scratchpad itself. It must be a real
directory with no symlinked part, and no process of this user may have a file or
its working directory inside it. The number does not say which session it is, so
whose folder it is stays the caller's check. Undo: restore
guard-recursive-rm.py.bak-20261225 beside this file.

Fails closed (Jeremy, 16 Dec 2026, after a security review of the dotfiles copy):
unreadable hook input is refused; an rm is found as any word (/bin/rm, \\rm,
"rm", behind sudo -u, nice, timeout, xargs, find -exec or any other prefix, in a
subshell or group) and inside sh/bash/zsh -c and eval payloads; find -delete is
refused; text with a recursive-looking rm that cannot be parsed is refused.
Not covered: commands hidden in variables, encodings or script files a shell
reads. Undo: restore guard-recursive-rm.py.bak-20261216 beside this file."""
import json, os, re, shlex, subprocess, sys, time

ROOT = "/tmp/qd-scratch/"
WORKTREES = re.compile(r"^" + re.escape(os.path.expanduser("~/repos/")) + r"[A-Za-z0-9._-]+-worktrees/[^/]+/(?:[^/]+/)*(?:target|target-gate)$")
UUID = r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"
SCRATCH = re.compile(r"/private/tmp/claude-%d/([^/]+)/(%s)" % (os.getuid(), UUID))
SHORT_SCRATCH = re.compile(r"/private/tmp/claude-%d/s/[0-9]+/scratchpad/.+" % os.getuid())
CLAUDE = os.path.expanduser("~/.claude")
FRESH_SECONDS = 30 * 60

def build_folder_ok(p):
    if not p.startswith("/") or ".." in p.split("/") or p != os.path.normpath(p):
        return False
    if not WORKTREES.match(p):
        return False
    return os.path.isdir(p) and not os.path.islink(p) and os.path.realpath(p) == p

OFFICE_STATE = os.path.expanduser("~/.local/state/quarterdeck/jeremys-mac")
OFFICE_KEEP = ("handoffs", "decisions")
WT_ROOT = re.compile(r"^" + re.escape(os.path.expanduser("~/repos/")) + r"[A-Za-z0-9._-]+-worktrees/.+$")
CARGO_SIG = "Signature: 8a477f597d28d172789f06886806bc55"

def open_inside(p):
    """Why p is in use (a process has a file or cwd inside it), or None."""
    out = subprocess.run(["/usr/sbin/lsof", "-n", "-P", "-w", "-u", str(os.getuid()), "-Fpn"],
                         capture_output=True, text=True, timeout=20)
    if out.returncode != 0 or not out.stdout.strip():
        return f"could not list open files (lsof exit {out.returncode})"
    pid = "?"
    for line in out.stdout.splitlines():
        if line.startswith("p"):
            pid = line[1:]
        elif line.startswith("n") and (line[1:] == p or line[1:].startswith(p + "/")):
            return f"process {pid} has {line[1:]} open"
    return None

def own_folder_refusal(p):
    """None if p is one of this office's own folders under the 22 Nov rule
    (1a or 2a) and not in use; a reason string if it matches neither or is
    refused; False if p is not under either root at all."""
    if not p.startswith("/") or ".." in p.split("/") or p != os.path.normpath(p):
        return False
    in_state = p.startswith(OFFICE_STATE + "/")
    in_wt = WT_ROOT.match(p) is not None
    if not (in_state or in_wt):
        return False
    if os.path.islink(p) or not os.path.isdir(p) or os.path.realpath(p) != p:
        return "it is not a real directory (a symlink, or a symlinked part)"
    if in_state:
        first = p[len(OFFICE_STATE) + 1:].split("/")[0]
        if first in OFFICE_KEEP:
            return f"{first}/ in the office state folder is kept"
    else:
        tag = os.path.join(p, "CACHEDIR.TAG")
        is_cargo = os.path.isfile(os.path.join(p, ".rustc_info.json"))
        if not is_cargo and os.path.isfile(tag):
            with open(tag) as f:
                is_cargo = f.readline().strip() == CARGO_SIG
        if not is_cargo:
            return "under a worktree root, only a Rust build folder (cargo's CACHEDIR.TAG or .rustc_info.json) may go"
        if os.path.lexists(os.path.join(p, ".git")):
            return "it holds a .git: a worktree, not a build folder"
    return open_inside(p)

def scratch_part_refusal(p):
    """None if p is a folder inside a scratchpad of the newer layout and not in
    use; a reason string if refused; False if p is not in such a scratchpad."""
    if not p.startswith("/") or ".." in p.split("/") or p != os.path.normpath(p):
        return False
    if p.startswith("/tmp/"):
        p = "/private" + p
    if not SHORT_SCRATCH.fullmatch(p):
        return False
    if os.path.islink(p) or not os.path.isdir(p) or os.path.realpath(p) != p:
        return "it is not a real directory (a symlink, or a symlinked part)"
    return open_inside(p)

def session_folder(p):
    """The /private/tmp form of p and its session id if p is written as a
    session's scratch folder, else None."""
    if not p.startswith("/") or ".." in p.split("/") or p != os.path.normpath(p):
        return None
    if p.startswith("/tmp/"):
        p = "/private" + p
    m = SCRATCH.fullmatch(p)
    return (p, m.group(1), m.group(2)) if m else None

def session_folder_refusal(p, slug, sid, own):
    """Why this session scratch folder may not be removed, or None if it may."""
    base = os.path.dirname(os.path.dirname(p))
    # Exact names only: the disk ignores case, the checks below do not.
    if slug not in os.listdir(base) or sid not in os.listdir(os.path.join(base, slug)):
        return "no folder with exactly that name"
    if os.path.islink(p) or not os.path.isdir(p) or os.path.realpath(p) != p:
        return "it is not a real directory (a symlink, or a symlinked part)"
    if not own:
        return "the hook input has no session_id, so this session's own folder cannot be ruled out"
    if sid == own:
        return "it is this session's own scratch folder"
    # 1. A live Claude Code process registered with this session id.
    reg = os.path.join(CLAUDE, "sessions")
    for name in os.listdir(reg):
        if not name.endswith(".json"):
            continue
        with open(os.path.join(reg, name)) as f:
            entry = json.load(f)
        if entry.get("sessionId") != sid:
            continue
        try:
            os.kill(int(entry["pid"]), 0)
        except ProcessLookupError:
            continue
        except PermissionError:
            pass
        return f"session {sid} is running (pid {entry['pid']})"
    # 2. A transcript of this session (or of its subagents) written recently.
    now = time.time()
    projects = os.path.join(CLAUDE, "projects")
    for proj in os.listdir(projects):
        files = [os.path.join(projects, proj, sid + ".jsonl")]
        for d, _, names in os.walk(os.path.join(projects, proj, sid)):
            files += [os.path.join(d, n) for n in names]
        for f in files:
            if os.path.lexists(f) and now - os.lstat(f).st_mtime < FRESH_SECONDS:
                return f"session {sid} wrote its transcript in the last {FRESH_SECONDS // 60} minutes ({f})"
    # 3. Any process of this user with a file or its cwd inside the folder.
    out = subprocess.run(["/usr/sbin/lsof", "-n", "-P", "-w", "-u", str(os.getuid()), "-Fpn"],
                         capture_output=True, text=True, timeout=20)
    if out.returncode != 0 or not out.stdout.strip():
        return f"could not list open files (lsof exit {out.returncode})"
    pid = "?"
    for line in out.stdout.splitlines():
        if line.startswith("p"):
            pid = line[1:]
        elif line.startswith("n") and (line[1:] == p or line[1:].startswith(p + "/")):
            return f"process {pid} has {line[1:]} open"
    return None

def deny(reason):
    print(json.dumps({"hookSpecificOutput": {
        "hookEventName": "PreToolUse",
        "permissionDecision": "deny",
        "permissionDecisionReason": reason}}))
    sys.exit(0)

def is_recursive_flag(tok):
    if tok == "--recursive":
        return True
    return tok.startswith("-") and not tok.startswith("--") and re.search(r"[rR]", tok[1:]) is not None

SHELLS = {"sh", "bash", "zsh", "dash", "ksh", "fish", "mksh", "busybox"}
SEPARATORS = {";", "&", "&&", "|", "||", "(", ")", "{", "}", "!", ";;"}

def simple_commands(text):
    """Split text into simple commands (lists of words). Raises ValueError on
    text shlex cannot parse."""
    text = re.sub(r"\\\n", " ", text).replace("`", " ; ").replace("\n", " ; ")
    lex = shlex.shlex(text, posix=True, punctuation_chars=";&|()<>")
    lex.whitespace_split = True
    cmds, cur = [], []
    for tok in lex:
        if tok in SEPARATORS or (tok and set(tok) <= set(";&|()")):
            if cur:
                cmds.append(cur)
            cur = []
        else:
            cur.append(tok)
    if cur:
        cmds.append(cur)
    return cmds

def word(tok):
    return os.path.basename(tok.lstrip("\\"))

def scan(text, depth=0):
    """None if text runs no recursive delete it can see; else "rm" for a
    recursive rm, or a reason string for anything else that deletes
    recursively or cannot be judged. Looks at every word, not only the command
    word, so wrappers (sudo -u, nice, timeout, xargs -0, find -exec, unknown
    prefixes) cannot hide an rm; and it reads the payload of sh -c and eval."""
    if depth > 4:
        return "shell commands nested too deep to judge"
    try:
        cmds = simple_commands(text)
    except ValueError:
        return "could not parse the command"
    found = None
    for toks in cmds:
        for j, t in enumerate(toks):
            w = word(t)
            if w == "rm" and any(is_recursive_flag(x) for x in toks[j + 1:] if x != "--"):
                found = found or "rm"
            elif w in SHELLS:
                for k in range(j + 1, len(toks)):
                    if re.fullmatch(r"-[A-Za-z]*c[A-Za-z]*", toks[k]) and k + 1 < len(toks):
                        inner = scan(toks[k + 1], depth + 1)
                        if inner:
                            return inner if inner != "rm" else f"a recursive rm inside {w} -c"
                        break
            elif w == "eval":
                inner = scan(" ".join(toks[j + 1:]), depth + 1)
                if inner:
                    return inner if inner != "rm" else "a recursive rm inside eval"
            elif w == "find" and any(x in ("-delete",) for x in toks[j + 1:]):
                return "find -delete removes files recursively"
    return found

# Hook input that cannot be read is refused: the guard fails closed.
try:
    hook_input = json.load(sys.stdin)
    cmd = hook_input.get("tool_input", {}).get("command", "")
    if not isinstance(cmd, str):
        raise TypeError("command is not a string")
except Exception as e:
    deny(f"recursive-rm guard could not read the hook input ({type(e).__name__})")

# Fast path only: with quotes and backslashes taken out (so r''m and -'r'f
# cannot hide), text with no rm word and no -delete runs nothing to judge.
# Everything else is parsed in full by scan().
norm = re.sub(r"[\\'\"]", "", re.sub(r"\\\n", " ", cmd))
if not re.search(r"\brm\b|-delete\b", norm):
    sys.exit(0)

verdict = scan(cmd)
if verdict is None:
    sys.exit(0)
# Unparseable text (an apostrophe in a heredoc, say) is refused only when,
# quotes removed, it shows an rm with a recursive-looking flag or -delete.
if verdict == "could not parse the command" and not re.search(
        r"\brm\b[^\n]*?\s(-[A-Za-z]*[rR]|--recursive)|\s-delete\b", norm):
    sys.exit(0)
if verdict != "rm":
    deny(f"recursive delete refused: {verdict}. Only one plain rm of an allowed path passes this guard")

# A recursive rm: allow only a single plain `rm <flags> <paths>` under ROOT.
if re.search(r"[;&|`\n<>*?\[\]{}~]|\$", cmd):
    deny(f"recursive rm is allowed only as one plain rm of paths under {ROOT} (no chaining, globs, variables or redirects)")
try:
    toks = shlex.split(cmd, posix=True)
except ValueError:
    deny("recursive rm: could not parse the command")
if not toks or os.path.basename(toks[0]) != "rm":
    deny(f"recursive rm is allowed only as a plain rm of paths under {ROOT}")
paths, opts_done = [], False
for t in toks[1:]:
    if not opts_done and t == "--":
        opts_done = True
    elif not opts_done and t.startswith("-"):
        continue
    else:
        paths.append(t)
if not paths:
    deny("recursive rm with no path")
if len(paths) == 1 and build_folder_ok(paths[0]):
    sys.exit(0)
if len(paths) == 1:
    try:
        why = own_folder_refusal(paths[0])
        if why is False:
            why = scratch_part_refusal(paths[0])
    except Exception as e:
        why = f"a check failed ({type(e).__name__}: {e})"
    if why is None:
        sys.exit(0)
    if why is not False:
        deny(f"recursive rm of {paths[0]} refused: {why}")
found = session_folder(paths[0]) if len(paths) == 1 else None
if found:
    try:
        own = hook_input.get("session_id")
        why = session_folder_refusal(*found, own if isinstance(own, str) else None)
    except Exception as e:
        why = f"a check failed ({type(e).__name__}: {e})"
    if why:
        deny(f"recursive rm of session scratch folder {found[0]} refused: {why}")
    sys.exit(0)
for p in paths:
    norm = os.path.normpath(p)
    if not (norm + "/").startswith(ROOT) or norm + "/" == ROOT or ".." in p.split("/"):
        deny(f"recursive rm outside {ROOT}: {p}")
sys.exit(0)
