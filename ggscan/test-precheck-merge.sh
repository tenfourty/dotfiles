#!/bin/bash
# test-precheck-merge.sh -- rows for files/ggshield-precheck.py on merge commits (bead runcove-knjke, 8 Dec 2026).
#   bash test-precheck-merge.sh [WORKDIR]            this tree's precheck: every row PASS
#   OLD=<path to an older ggshield-precheck.py> bash test-precheck-merge.sh [WORKDIR]
#       also runs the rows marked [red-on-old] against that file: they MUST FAIL there (git show HEAD~:ggscan/files/ggshield-precheck.py > file)
# The bug: the precheck read `git diff-tree -m` (one diff per parent) as if every listed path were added by the commit, so a merge of main
# into a branch listed main's own ignore-list paths (vendor/ ...) as added by the push although the remote has them.
# No sudo, no install, nothing live touched; WORKDIR must not exist or be empty; nothing is deleted.
SRC=$(cd "$(dirname "$0")" && pwd -P)
W=${1:-/private/tmp/qd-scratch/knjke/run}
[ "$(id -u)" -ne 0 ] || { echo "run as the user, not root" >&2; exit 2; }
mkdir -p "$W" && [ -z "$(ls -A "$W")" ] || { echo "WORKDIR $W must be empty" >&2; exit 2; }
pass=0; fail=0
ok() { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
g() { env -i PATH=/opt/homebrew/bin:/usr/bin:/bin HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 \
      GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t git -c core.hooksPath=/dev/null -c commit.gpgsign=false -c init.defaultBranch=main "$@" </dev/null; }
# pc PRECHECK RANGE: runs the precheck in the current repo, prints nothing, returns its exit code
pc() { env -i PATH=/opt/homebrew/bin:/usr/bin:/bin HOME=/nonexistent GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_NO_REPLACE_OBJECTS=1 \
       python3 -I "$1" "$2" </dev/null >/dev/null 2>&1; }
# row NAME EXPECT(0 allowed|1 refused) RANGE [red]: expect on this tree; with red and OLD set, the old file must give the opposite
row() {
    pc "$SRC/files/ggshield-precheck.py" "$3"; rc=$?
    if [ "$rc" = "$2" ]; then ok "$1 (this tree: rc $rc)"; else bad "$1 (this tree: rc $rc, wanted $2)"; fi
    if [ "$4" = red ] && [ -n "${OLD:-}" ]; then
        pc "$OLD" "$3"; rc=$?
        if [ "$rc" != "$2" ]; then ok "$1 [red-on-old] (old: rc $rc)"; else bad "$1 [red-on-old] (old gave rc $rc, the same as this tree)"; fi
    fi
}
# fresh NAME: a bare "remote" and a clone whose main holds vendor/old.rs and r.txt, pushed; cwd = the clone
fresh() {
    mkdir "$W/$1" && g init -q --bare "$W/$1/remote.git" && g clone -q "$W/$1/remote.git" "$W/$1/c" 2>/dev/null && cd "$W/$1/c" || exit 2
    mkdir -p vendor && echo old > vendor/old.rs && echo r > r.txt && g add -A && g commit -qm base && g push -q origin main 2>/dev/null
}
commit() { g add -A && g commit -qm "$1"; }

# M1: the bug. main gains vendor/new.rs AFTER the branch point and is pushed; the branch (not pushed) merges main. Range = what the remote lacks.
fresh m1; g checkout -qb br; echo b > b.txt; commit b
g checkout -q main; mkdir -p vendor; echo new > vendor/new.rs; commit "main adds vendor"; g push -q origin main 2>/dev/null
g checkout -q br; g merge -q --no-edit main >/dev/null 2>&1; g fetch -q origin
row "M1 merge of main brings an ignore-list path the remote already has: allowed" 0 "br ^origin/main" red
# M2: same, but the merge itself adds another vendor path no parent has (an evil merge): refused
mkdir -p vendor; echo evil > vendor/evil.rs; g add -A; g commit -q --amend --no-edit
row "M2 the merge adds a vendor path new to every parent: refused" 1 "br ^origin/main"
# M3: a normal commit adds a vendor path: refused
fresh m3; g checkout -qb br; mkdir -p vendor; echo n > vendor/n.rs; commit n; g fetch -q origin
row "M3 a normal commit adds a vendor path: refused" 1 "br ^origin/main"
# M4: a normal commit whose first parent is on the remote adds nothing ignored: allowed (no regression)
fresh m4; g checkout -qb br; echo x > x.txt; commit x; g fetch -q origin
row "M4 a normal commit of an ordinary path: allowed" 0 "br ^origin/main"
# M5: the branch's own commit adds a vendor path, then main is merged in: the commit is in the range, refused
fresh m5; g checkout -qb br; mkdir -p vendor; echo n > vendor/n.rs; commit n
g checkout -q main; echo m > m.txt; commit m; g push -q origin main 2>/dev/null; g checkout -q br; g merge -q --no-edit main >/dev/null 2>&1; g fetch -q origin
row "M5 a vendor path added by a branch commit that is then merged with main: refused" 1 "br ^origin/main"
# M6: second parent unpushed holds the vendor path (merge made on main's side: main merges br): refused, br's commit is in the range
fresh m6; g checkout -qb br; mkdir -p vendor; echo n > vendor/n.rs; commit n
g checkout -q main; echo m > m.txt; commit m; g merge -q --no-edit br >/dev/null 2>&1; g fetch -q origin
row "M6 the vendor path is in the unpushed second parent: refused" 1 "main ^origin/main"
# M7: octopus of two branches off an old main, main having moved on with a vendor file: allowed when merging main + a plain branch
fresh m7; g checkout -qb b1; echo 1 > one.txt; commit one; g checkout -q main; g checkout -qb b2; echo 2 > two.txt; commit two
g checkout -q main; mkdir -p vendor; echo new > vendor/new.rs; commit "main adds vendor"; g push -q origin main 2>/dev/null
g checkout -q b1; g merge -q --no-edit b2 main >/dev/null 2>&1; g fetch -q origin
[ "$(g rev-list --parents -1 HEAD | wc -w)" -eq 4 ] && ok "M7 setup: HEAD is an octopus with 3 parents" || bad "M7 setup: HEAD is not an octopus"
row "M7 octopus (b1 + b2 + main) bringing main's vendor path: allowed" 0 "b1 ^origin/main" red
# M8: the same octopus where b2 itself added a vendor path: refused (b2's commit is in the range)
fresh m8; g checkout -qb b1; echo 1 > one.txt; commit one; g checkout -q main; g checkout -qb b2; mkdir -p vendor; echo 2 > vendor/two.rs; commit two
g checkout -q main; echo m > m.txt; commit m; g push -q origin main 2>/dev/null
g checkout -q b1; g merge -q --no-edit b2 main >/dev/null 2>&1; g fetch -q origin
[ "$(g rev-list --parents -1 HEAD | wc -w)" -eq 4 ] || bad "octopus setup failed"
row "M8 octopus where a second parent's commit adds a vendor path: refused" 1 "b1 ^origin/main"
# M9: an evil octopus: the merge commit adds a vendor path no parent has
mkdir -p vendor; echo evil > vendor/evil.rs; g add -A; g commit -q --amend --no-edit; g fetch -q origin
row "M9 octopus merge itself adds a vendor path: refused" 1 "b1 ^origin/main"
# M10: main's own commit that adds vendor/new.rs was never pushed, so range "br ^origin/main" holds it as a commit of its own: refused (fail closed)
fresh m10; g checkout -qb br; echo b > b.txt; commit b; g checkout -q main; mkdir -p vendor; echo new > vendor/new.rs; commit "main adds vendor"
g checkout -q br; g merge -q --no-edit main >/dev/null 2>&1
row "M10 range holds main's own unpushed commit that adds vendor: refused (fail closed)" 1 "br ^origin/main"
# M11: LFS pointer already in main, merged in: allowed; a new pointer in a normal commit: refused
fresh m11; g checkout -qb br; echo b > b.txt; commit b; g checkout -q main
printf 'version https://git-lfs.github.com/spec/v1\noid sha256:%064d\nsize 5\n' 0 > p.bin; commit lfs; g push -q origin main 2>/dev/null
g checkout -q br; g merge -q --no-edit main >/dev/null 2>&1; g fetch -q origin
row "M11 merge brings an LFS pointer the remote already has: allowed" 0 "br ^origin/main" red
printf 'version https://git-lfs.github.com/spec/v1\noid sha256:%064d\nsize 6\n' 1 > q.bin; commit lfs2
row "M11b a new LFS pointer in a normal commit after the merge: refused" 1 "br ^origin/main"
# M12: a root commit (no parent) adding a vendor path: refused
mkdir "$W/m12" && cd "$W/m12" && g init -q . && mkdir -p vendor && echo v > vendor/v.rs && commit root
row "M12 a root commit adding a vendor path: refused" 1 "HEAD"

# E1 (review, 8 Dec 2026): the merge EDITS a path main added (against the branch parent it is A, against main it is M): differs from every parent, refused
fresh e1; g checkout -qb br; echo b > b.txt; commit b
g checkout -q main; echo new > vendor/new.rs; commit "main adds vendor"; g push -q origin main 2>/dev/null
g checkout -q br; g merge -q --no-edit main >/dev/null 2>&1
echo edited > vendor/new.rs; g add -A; g commit -q --amend --no-edit; g fetch -q origin
row "E1 the merge edits a vendor path that one parent lacks: refused" 1 "br ^origin/main" red
# E2: the merge turns a plain file main added into an LFS pointer
fresh e2; g checkout -qb br; echo b > b.txt; commit b
g checkout -q main; echo plain > p.bin; commit "main adds p.bin"; g push -q origin main 2>/dev/null
g checkout -q br; g merge -q --no-edit main >/dev/null 2>&1
printf 'version https://git-lfs.github.com/spec/v1\noid sha256:%064d\nsize 5\n' 0 > p.bin; g add -A; g commit -q --amend --no-edit; g fetch -q origin
row "E2 the merge makes a file one parent lacks an LFS pointer: refused" 1 "br ^origin/main" red
# E3: the branch deleted vendor/old.rs; the merge of main brings it back with new content (A against br, M against main)
fresh e3; g checkout -qb br; g rm -q vendor/old.rs; commit del
g checkout -q main; echo m > m.txt; commit m; g push -q origin main 2>/dev/null
g checkout -q br; g merge -q --no-edit main >/dev/null 2>&1
mkdir -p vendor; echo changed > vendor/old.rs; g add -A; g commit -q --amend --no-edit; g fetch -q origin
row "E3 a path deleted on one parent and re-added with new content by the merge: refused" 1 "br ^origin/main" red
# E5: control, the merge keeps main's version of a path the branch lacks: allowed
fresh e5; g checkout -qb br; echo b > b.txt; commit b
g checkout -q main; echo new > vendor/new.rs; commit m; g push -q origin main 2>/dev/null
g checkout -q br; g merge -q --no-edit main >/dev/null 2>&1; g fetch -q origin
row "E5 control: the merge keeps main's vendor file: allowed" 0 "br ^origin/main"

echo "rows: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
