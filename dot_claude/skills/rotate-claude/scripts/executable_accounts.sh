#!/bin/bash
# accounts.sh [pick]: the Mac's view of every account's usage (cswap reads it for the OAuth logins).
# With "pick", print only the token label of the account with the most 7-day headroom (5h and 7d under 80%).
set -euo pipefail
j=$(cswap list --json 2>/dev/null)
label='((.alias // .email) | sub("@.*";"")) + "-tok"'
if [ "${1:-}" = pick ]; then
  printf '%s' "$j" | jq -r "[.accounts[] | select((.disabled != true) and (.usage.sevenDay.pct // 100) < 80 and (.usage.fiveHour.pct // 0) < 80)]
    | sort_by(.usage.sevenDay.pct, .usage.sevenDay.resetsAt) | .[0] // empty | $label"
else
  printf '%s' "$j" | jq -r ".accounts[] | \"\($label)\t5h=\(.usage.fiveHour.pct // \"-\")\t7d=\(.usage.sevenDay.pct // \"-\")\treset=\(.usage.sevenDay.clock // \"-\")\tmac_active=\(.active)\""
fi
