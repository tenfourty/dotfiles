#!/bin/bash
# rotate.sh <label-tok>: on every hc machine except those in rotate.conf, switch cswap to the setup-token
# slot named exactly <label-tok> and disable every other slot (token, never a login); a machine without that
# slot gets a copy from one that has it. Then start each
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
noslot=$(mktemp); okm=$(mktemp); trap 'rm -f "$noslot" "$okm"' EXIT
switch() { timeout 90 hc exec --on "$1" -- bash -lc "export container=podman; PATH=\$HOME/.local/bin:\$PATH; echo $sw | base64 -d | sh" </dev/null 2>&1 | tr '\n' ' '; }
for m in $machines; do
  case " $skip " in *" $m "*) echo "[$m] skipped (rotate.conf)"; continue;; esac
  ( out=$(switch "$m")
    case "$out" in
      *"$lab"*"(active)"*) echo "[$m] ok:$out"; echo "$m" >>"$okm";;
      *"NO SLOT"*) echo "$m" >>"$noslot";;
      *) echo "[$m] CHECK switch: $out";;
    esac ) &
done; wait
# A machine without the slot gets a copy of it from a machine that switched to it (Jeremy, 11 Dec 2026): the
# setup token goes donor export | target import through hc and is never printed. A setup token does not
# refresh, so copies hold (a copied login breaks when another machine refreshes it).
for m in $(cat "$noslot"); do
  donor=$(head -1 "$okm")
  [ -n "$donor" ] || { echo "[$m] CHECK switch: NO SLOT $lab, and no machine has it to copy from"; continue; }
  dn=$(timeout 90 hc exec --on "$donor" -- bash -lc "PATH=\$HOME/.local/bin:\$PATH; cswap list 2>&1" </dev/null 2>&1 |
       grep -E "^ +[0-9]+: $lab \(" | sed -E 's/^ +([0-9]+):.*/\1/' | head -1)
  [ -n "$dn" ] || { echo "[$m] CHECK switch: NO SLOT $lab, and donor $donor lists none"; continue; }
  imp=$(timeout 90 hc exec --on "$donor" -- bash -lc "PATH=\$HOME/.local/bin:\$PATH; cswap export - --account $dn" </dev/null 2>/dev/null |
        timeout 90 hc exec -i --on "$m" -- bash -lc "PATH=\$HOME/.local/bin:\$PATH; cswap import - --force" 2>&1 | grep -E "^Done:" | head -1)
  case "$imp" in *"1 imported"*|*"1 overwritten"*) ;; *) echo "[$m] CHECK copy of $lab from $donor failed: ${imp:-no Done line}"; continue;; esac
  out=$(switch "$m")
  case "$out" in *"$lab"*"(active)"*) echo "[$m] ok (copied $lab from $donor):$out";; *) echo "[$m] CHECK switch after copy: $out";; esac
done
msg="jeremys-mac (on Jeremy's ask): this machine's Claude account was switched to ${lab%-tok} after a usage limit. Catch up on your messages and carry on with your top priority."
hc ls --json </dev/null | jq -r '.terminals[] | select(.agent=="claude-code" and (.address|contains("/"))) | "\(.address) \(.status)"' |
while read -r t st; do
  m=${t%%/*}; case " $skip " in *" $m "*) continue;; esac
  scr=$(timeout 30 hc read "$t" </dev/null 2>&1 | tail -15)
  if printf '%s' "$scr" | grep -q "Usage limit reached\|hit your .*limit"; then
    timeout 60 hc send --force "$t" "$msg" </dev/null >/dev/null 2>&1 && echo "[$t] nudged (was $st)" || echo "[$t] CHECK nudge failed"
  elif [ "$st" = blocked ] || [ "$st" = error ]; then echo "[$t] CHECK $st, not on the limit screen (a prompt?)"; fi
done
