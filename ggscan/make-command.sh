#!/bin/sh
# make-command.sh -- prints Jeremy's two command lines (install and undo), no sudo, changes nothing.
#   sh make-command.sh [SRCDIR]       SRCDIR defaults to the folder of this script
# The inline shell text is bootstrap.txt (one line, no single quotes), so the page, the test and the command are the same bytes.
# It runs as root from `sudo /bin/sh -c`, so no file the user can write is read before its own sha-256 has been checked on a
# root-only copy: it copies install.sh (or uninstall.sh) with `cat < src > copy` (a symlink or a FIFO in the source folder is read ONCE, into
# a regular file; round 9; round 10: at most 1 MiB by head -c (about 40 times the real script, 24 KB), and killed after 15 s, so a link to /dev/zero
# cannot fill the disk and a FIFO with no writer cannot hang the run; an oversize file just fails the pin) into a mktemp -d dir (0700, root), requires -f and ! -L on the copy, checks the COPY against the pin on the
# command line, then runs the copy with --from SRCDIR (the copy then takes the tree from there into the same closed dir and checks
# it against its own embedded manifest). Absolute paths all through; run it from /bin/zsh -f so no startup file can shadow sudo.
PATH=/usr/bin:/bin
SRC=$(cd "$(dirname "$0")" && pwd -P) || exit 1
D=${1:-$SRC}
B=$(cat "$SRC/bootstrap.txt")
case $B in *"'"*) echo "make-command.sh: bootstrap.txt holds a single quote" >&2; exit 1 ;; esac
si=$(shasum -a 256 < "$SRC/install.sh" | cut -d' ' -f1)
su=$(shasum -a 256 < "$SRC/uninstall.sh" | cut -d' ' -f1)
echo "INSTALL:"
echo "/usr/bin/sudo /bin/sh -c '$B' sh $D install.sh $si"
echo "UNDO:"
echo "/usr/bin/sudo /bin/sh -c '$B' sh $D uninstall.sh $su"
