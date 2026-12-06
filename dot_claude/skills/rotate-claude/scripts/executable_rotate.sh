#!/bin/bash
# rotate.sh <label-tok>: on every hc machine except those in rotate.conf, switch cswap to the setup-token
# slot named exactly <label-tok> and disable every other slot (token, never a login). Then start each
# Claude session that sat on the usage limit with a one-line carry-on prompt. Prints one line per machine
# and per session it touched; "CHECK" lines need a look.
set -uo pipefail
lab=${1:?usage: rotate.sh <label>-tok}
here=$(cd "$(dirname "$0")/.." && pwd)
skip=$(grep -v '^#' "$here/rotate.conf" | tr '\n' ' ')
sw=$(base64 <<EOS | tr -d '\n'
n=\$(cswap list 2>&1 | grep -E "^ +[0-9]+: $lab \(" | sed -E 's/^ +([0-9]+):.*/\1/' | head -1)
[ -n "\$n" ] || { echo "NO SLOT $lab"; exit 3; }
cswap enable "\$n" >/dev/null 2>&1; cswap switch "\$n" --force >/dev/null 2>&1
for o in \$(cswap list 2>&1 | grep -E "^ +[0-9]+:" | grep -v "(disabled)" | grep -v "(active)" | sed -E 's/^ +([0-9]+):.*/\1/'); do cswap disable "\$o" >/dev/null 2>&1; done
cswap list 2>&1 | grep "(active)" | sed -E 's/ +/ /g'
EOS
)
machines=$(hc machine ls --json </dev/null | jq -r '.machines[] | select(.state=="connected") | .name')
for m in $machines; do
  case " $skip " in *" $m "*) echo "[$m] skipped (rotate.conf)"; continue;; esac
  ( out=$(timeout 90 hc exec --on "$m" -- bash -lc "export container=podman; PATH=\$HOME/.local/bin:\$PATH; echo $sw | base64 -d | sh" </dev/null 2>&1 | tr '\n' ' ')
    case "$out" in *"$lab"*"(active)"*) echo "[$m] ok:$out";; *) echo "[$m] CHECK switch: $out";; esac ) &
done; wait
msg="jeremys-mac (on Jeremy's ask): this machine's Claude account was switched to ${lab%-tok} after a usage limit. Catch up on your messages and carry on with your top priority."
hc ls --json </dev/null | jq -r '.terminals[] | select(.agent=="claude-code" and (.address|contains("/"))) | "\(.address) \(.status)"' |
while read -r t st; do
  m=${t%%/*}; case " $skip " in *" $m "*) continue;; esac
  scr=$(timeout 30 hc read "$t" </dev/null 2>&1 | tail -15)
  if printf '%s' "$scr" | grep -q "Usage limit reached\|hit your .*limit"; then
    timeout 60 hc send --force "$t" "$msg" </dev/null >/dev/null 2>&1 && echo "[$t] nudged (was $st)" || echo "[$t] CHECK nudge failed"
  elif [ "$st" = blocked ] || [ "$st" = error ]; then echo "[$t] CHECK $st, not on the limit screen (a prompt?)"; fi
done
