#!/bin/sh
# clean.sh CMD...: run CMD in a clean environment (env -i): an empty HOME, a fixed PATH, and no system gitconfig.
#   sh clean.sh bash test-manifest.sh /tmp/some-new-workdir
#   sh clean.sh ONLY=5c bash test-r8.sh r8 /tmp/some-new-workdir       (variables before the command go to the suite)
#   CLEAN_NOSYS=0 sh clean.sh ...    read the system gitconfig as /dev/null instead of not at all (r8 section 5b needs it)
#   CLEAN_HOME=DIR sh clean.sh ...   use DIR as HOME (default: $TMPDIR/ggscan-clean-home, created empty)
# Why: a login shell here carries the forced GIT_CONFIG_* variables, and the live system gitconfig holds hook.ggscan.event;
# either one makes git inside a suite behave differently from the staged tree under test. Suites must be run from this folder,
# and every WORKDIR argument must name a folder that does not exist yet (no suite deletes anything).
# test-zshenv-scrubbed.sh reads $HOME/.cargo/env through the zshenv under test: run it as
#   sh clean.sh env HOME=$HOME sh test-zshenv-scrubbed.sh
H=${CLEAN_HOME:-${TMPDIR:-/tmp}/ggscan-clean-home}
mkdir -p "$H" || exit 2
NS=GIT_CONFIG_NOSYSTEM=1; [ "${CLEAN_NOSYS:-1}" = 0 ] && NS=GIT_CONFIG_SYSTEM=/dev/null
exec /usr/bin/env -i HOME="$H" PATH="/opt/homebrew/opt/gawk/libexec/gnubin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin" TERM=dumb "$NS" "$@"
