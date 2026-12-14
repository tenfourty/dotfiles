# ggshield-hookchain.sh -- SOURCED by the hooks beside it (never run): finds the repo's own hook for the hook name given.
# Why (Jeremy, 20 Nov 2026, d_01M7X23WCHX9444TB7FY9BA9SF, ~/docs/decisions.md): the login and launchd environments force
# core.hooksPath to this directory (GIT_CONFIG_COUNT=1, GIT_CONFIG_KEY_0=core.hooksPath, GIT_CONFIG_VALUE_0=<this dir>),
# which outranks a repo's own core.hooksPath (husky and similar), so this directory's pre-push scan runs for every repo.
# One file per git hook name lives here (a symlink to ggshield-hookchain, plus the real pre-commit and pre-push); each runs
# the repo's OWN hook of that name, so the repo's hooks still run.
#
# The repo's own hooks directory is its core.hooksPath read from the repo's local and worktree config ONLY (global and
# system config and the forced environment are left out of that read), taken relative to the directory git runs the hook
# in (the worktree top, or the git dir of a bare repo) as git does; with none set, <git-common-dir>/hooks. A hook that is
# not an executable file is skipped as git skips it. The repo hook is never this directory's own file (-ef), so a repo that
# points at this directory cannot make a wrapper call itself.
# The repo's hook gets the environment minus OUR forced GIT_CONFIG_* (_gh_unforce): nested git calls inside it behave as the
# repo expects (its own hooksPath). Justified: the push or commit that ran the hook already went through this directory,
# and husky/lefthook read their own setting. Cost: a git push started INSIDE a repo hook is not scanned. Only an exact
# match of our pair (core.hooksPath = this directory) is removed, wherever it sits in the list; a tool's own GIT_CONFIG_* is kept.
# Needs only POSIX sh and git: no python, so the often-run hooks (reference-transaction, post-index-change) stay cheap.

_gh_self=${0%/*}
[ "$_gh_self" = "$0" ] && _gh_self=.
_gh_dir=$(cd "$_gh_self" 2>/dev/null && pwd -P) || {
    echo 'ggshield hookchain: cannot find the directory of this hook' >&2
    exit 1
}

# Our forced entry may sit at any index N of the list (~/.zshenv APPENDS it to a parent's own GIT_CONFIG_* since round 6), so the
# strip looks for the exact pair KEY_i=core.hooksPath and VALUE_i = this directory in every index below COUNT, removes only
# those entries and re-packs the others down (a foreign entry keeps its place and value; COUNT shrinks; at 0 it is unset).
_gh_is_ours_at() { # INDEX
    eval "_gh_k=\${GIT_CONFIG_KEY_$1-} _gh_v=\${GIT_CONFIG_VALUE_$1-}"
    [ "$_gh_k" = core.hooksPath ] && [ -n "$_gh_v" ] && [ "$(cd "$_gh_v" 2>/dev/null && pwd -P)" = "$_gh_dir" ]
}

_gh_unforce() {
    _gh_n=${GIT_CONFIG_COUNT:-}
    case $_gh_n in '' | *[!0-9]*) return 0 ;; esac
    [ "${#_gh_n}" -le 4 ] || return 0
    _gh_n=$((_gh_n + 0))
    _gh_i=0
    while [ "$_gh_i" -lt "$_gh_n" ]; do
        if _gh_is_ours_at "$_gh_i"; then
            _gh_j=$_gh_i
            while [ $((_gh_j + 1)) -lt "$_gh_n" ]; do
                _gh_nx=$((_gh_j + 1))
                eval "if [ \"\${GIT_CONFIG_KEY_$_gh_nx+set}\" ]; then GIT_CONFIG_KEY_$_gh_j=\$GIT_CONFIG_KEY_$_gh_nx; export GIT_CONFIG_KEY_$_gh_j; else unset GIT_CONFIG_KEY_$_gh_j; fi
                      if [ \"\${GIT_CONFIG_VALUE_$_gh_nx+set}\" ]; then GIT_CONFIG_VALUE_$_gh_j=\$GIT_CONFIG_VALUE_$_gh_nx; export GIT_CONFIG_VALUE_$_gh_j; else unset GIT_CONFIG_VALUE_$_gh_j; fi"
                _gh_j=$_gh_nx
            done
            eval "unset GIT_CONFIG_KEY_$_gh_j GIT_CONFIG_VALUE_$_gh_j"
            _gh_n=$((_gh_n - 1))
            continue # the entry now at this index is a different one: look at it too
        fi
        _gh_i=$((_gh_i + 1))
    done
    if [ "$_gh_n" -eq 0 ]; then unset GIT_CONFIG_COUNT; else GIT_CONFIG_COUNT=$_gh_n; export GIT_CONFIG_COUNT; fi
}

# _gh_find NAME: sets _gh_hook to the repo's own hook (empty when there is none).
# Fast path (no git started: git costs about 25 ms a call here and reference-transaction runs twice per ref update): git
# runs a hook in the worktree top, so when GIT_DIR, GIT_WORK_TREE and GIT_COMMON_DIR are not set, `.git` there is a
# directory, and neither its config nor its config.worktree mentions hookspath or include (one grep), the repo's hooks are
# `.git/hooks`. Anything else (a gitfile, a bare repo, a linked worktree, a hooksPath, an include) takes the slow path,
# which asks git.
_gh_find() {
    _gh_hook=
    _gh_hp=
    if [ -z "${GIT_DIR:-}${GIT_WORK_TREE:-}${GIT_COMMON_DIR:-}" ] && [ -d .git ]; then
        _gh_cf=.git/config
        [ -f .git/config.worktree ] && _gh_cf=".git/config .git/config.worktree"
        # shellcheck disable=SC2086
        grep -qiE -e hookspath -e include $_gh_cf 2>/dev/null </dev/null
        [ $? -eq 1 ] && _gh_hp=.git/hooks
    fi
    if [ -z "$_gh_hp" ]; then
        _gh_hp=$(unset GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS; GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 \
            git config --type=path --get core.hooksPath 2>/dev/null </dev/null)
        if [ -z "$_gh_hp" ]; then
            _gh_hp=$(git rev-parse --git-common-dir 2>/dev/null </dev/null) || return 0
            [ -n "$_gh_hp" ] || return 0
            _gh_hp=$_gh_hp/hooks
        fi
    fi
    _gh_cand=$_gh_hp/$1
    [ -f "$_gh_cand" ] && [ -x "$_gh_cand" ] || return 0
    [ "$_gh_cand" -ef "$_gh_dir/$1" ] && return 0
    _gh_hook=$_gh_cand
}
