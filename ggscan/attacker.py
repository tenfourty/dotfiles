#!/usr/bin/env python3
"""attacker.py -- test helper for test-r8.sh (finding 2, the tail-rewrite race). Run as the SAME user that owns the script.
   python3 -I attacker.py LOGFILE WATCH TARGET MARKER [TIMEOUT_S]
Waits until WATCH appears in LOGFILE (the victim has started its long step), then rewrites, in place and keeping the inode, the last
line `echo "install.sh: done."` of TARGET into `touch MARKER`. If the victim reads TARGET piece by piece while it runs, it then runs
`touch MARKER`. Prints REWRITTEN or NOT-REACHED; after the rewrite it also writes MARKER.attacker-ran (round 17), so a test can
tell "the attacker's line did not run" from "the attacker never ran"."""
import sys, time, os

log, watch, target, marker = sys.argv[1:5]
limit = float(sys.argv[5]) if len(sys.argv) > 5 else 400.0
end = time.time() + limit
while time.time() < end:
    try:
        if watch.encode() in open(log, "rb").read():
            break
    except OSError:
        pass
    time.sleep(0.02)
else:
    print("NOT-REACHED")
    sys.exit(0)
data = open(target, "rb").read()
old = b'echo "install.sh: done."'
i = data.rfind(old)
if i < 0:
    print("NO-LINE")
    sys.exit(1)
new = ("touch %s" % marker).encode()
fd = os.open(target, os.O_WRONLY)          # same inode, no rename: what a process running as the user can do to a user-owned file
os.lseek(fd, i, os.SEEK_SET)
os.write(fd, new + b"\n:\n")
os.ftruncate(fd, i + len(new) + 3)
os.close(fd)
open(marker + ".attacker-ran", "w").write("rewrote %s\n" % target)   # round 17: the proof that the attacker ran, written by the attacker itself
print("REWRITTEN")
