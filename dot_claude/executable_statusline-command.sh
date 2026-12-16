#!/bin/bash
# Claude Code Status Line
# <starship> | wt:feature-x | ctx:85% | cache:3m12s | $1.23 | 14m | +42/-8 | 5h:12% 7d:5% | bat:18%
# Cache indicator: counts down from 5min TTL. Shows COLD if expired.

input=$(cat)
now=$(date +%s)
cache_file="/tmp/.claude-statusline-cache-$$"
session_id=$(echo "$input" | jq -r '.session_id // empty')
[ -n "$session_id" ] && cache_file="/tmp/.claude-statusline-${session_id}"

# --- Starship prompt (strip ANSI for clean text) ---
starship_out=$(starship prompt 2>/dev/null | sed 's/%{//g; s/%}//g' | tr -d '\n')

if [ -z "$starship_out" ]; then
  cwd=$(echo "$input" | jq -r '.workspace.current_dir // .cwd // empty')
  user=$(whoami)
  host=$(hostname -s)
  current_dir="${cwd/#$HOME/~}"
  git_info=""
  if [ -n "$cwd" ] && git -C "$cwd" rev-parse --git-dir > /dev/null 2>&1; then
    branch=$(git -C "$cwd" branch --show-current 2>/dev/null || git -C "$cwd" rev-parse --short HEAD 2>/dev/null)
    git_status=""
    ! git -C "$cwd" diff --quiet 2>/dev/null && git_status="${git_status}*"
    ! git -C "$cwd" diff --cached --quiet 2>/dev/null && git_status="${git_status}+"
    [ -n "$(git -C "$cwd" ls-files --others --exclude-standard 2>/dev/null)" ] && git_status="${git_status}?"
    git -C "$cwd" rev-parse --verify refs/stash >/dev/null 2>&1 && git_status="${git_status}$"
    [ -n "$branch" ] && git_info=" (${branch}${git_status})"
  fi
  starship_out=$(printf "%s@%s:%s%s" "$user" "$host" "$current_dir" "$git_info")
fi

# --- Worktree (from JSON, only if active) ---
worktree=$(echo "$input" | jq -r '.workspace.git_worktree // .worktree.name // empty')
wt_display=""
[ -n "$worktree" ] && wt_display="wt:${worktree}"

# --- Context window remaining ---
remaining=$(echo "$input" | jq -r '.context_window.remaining_percentage // empty')
[ -n "$remaining" ] && ctx_display=$(printf "ctx:%.0f%%" "$remaining") || ctx_display=""

# --- Prompt cache TTL (5min = 300s) ---
# Track when the statusline data changes (means an API call happened).
# Compare current input hash to last seen — if different, an API call just happened.
cache_display=""
input_hash=$(echo "$input" | jq -r '.context_window.total_input_tokens // .cost.total_cost_usd // empty')
if [ -n "$input_hash" ]; then
  last_hash=""
  last_stamp="$now"
  if [ -f "$cache_file" ]; then
    last_hash=$(head -1 "$cache_file" 2>/dev/null)
    last_stamp=$(tail -1 "$cache_file" 2>/dev/null)
  fi
  # If tokens/cost changed, a new API call happened — reset the timer
  if [ "$input_hash" != "$last_hash" ]; then
    last_stamp="$now"
  fi
  printf "%s\n%s\n" "$input_hash" "$last_stamp" > "$cache_file"
  elapsed=$(( now - last_stamp ))
  ttl=$(( 300 - elapsed ))
  if [ "$ttl" -le 0 ]; then
    cache_display="cache:COLD"
  else
    cache_min=$(( ttl / 60 ))
    cache_sec=$(( ttl % 60 ))
    cache_display=$(printf "cache:%dm%02ds" "$cache_min" "$cache_sec")
  fi
fi

# --- Session cost ---
cost=$(echo "$input" | jq -r '.cost.total_cost_usd // empty')
if [ -n "$cost" ]; then
  cost_display=$(awk "BEGIN { c=$cost; if (c < 1) printf \"\$%.0f¢\", c*100; else printf \"\$%.2f\", c }")
else
  cost_display=""
fi

# --- Session duration ---
duration_ms=$(echo "$input" | jq -r '.cost.total_duration_ms // empty')
if [ -n "$duration_ms" ]; then
  total_sec=$((duration_ms / 1000))
  if [ "$total_sec" -ge 3600 ]; then
    duration_display=$(printf "%dh%dm" $((total_sec / 3600)) $(((total_sec % 3600) / 60)))
  elif [ "$total_sec" -ge 60 ]; then
    duration_display=$(printf "%dm" $((total_sec / 60)))
  else
    duration_display=$(printf "%ds" "$total_sec")
  fi
else
  duration_display=""
fi

# --- Lines changed ---
added=$(echo "$input" | jq -r '.cost.total_lines_added // empty')
removed=$(echo "$input" | jq -r '.cost.total_lines_removed // empty')
lines_display=""
if [ -n "$added" ] || [ -n "$removed" ]; then
  a="${added:-0}"
  r="${removed:-0}"
  [ "$a" -gt 0 ] || [ "$r" -gt 0 ] && lines_display="+${a}/-${r}"
fi

# --- Rate limits ---
five=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty')
week=$(echo "$input" | jq -r '.rate_limits.seven_day.used_percentage // empty')
rate_display=""
[ -n "$five" ] && rate_display="5h:$(printf '%.0f' "$five")%"
[ -n "$week" ] && rate_display="$rate_display 7d:$(printf '%.0f' "$week")%"
rate_display="${rate_display## }"

# --- Battery (only when low <20%) — Mac: pmset, Linux: /sys ---
bat_display=""
if command -v pmset &>/dev/null; then
  bat_pct=$(pmset -g batt 2>/dev/null | grep -o '[0-9]*%' | head -1 | tr -d '%')
elif [ -f /sys/class/power_supply/BAT0/capacity ]; then
  bat_pct=$(cat /sys/class/power_supply/BAT0/capacity 2>/dev/null)
fi
[ -n "$bat_pct" ] && [ "$bat_pct" -lt 20 ] 2>/dev/null && bat_display="bat:${bat_pct}%"

# --- Assemble ---
parts=("$starship_out")
[ -n "$wt_display" ] && parts+=("$wt_display")
[ -n "$ctx_display" ] && parts+=("$ctx_display")
[ -n "$cache_display" ] && parts+=("$cache_display")
[ -n "$cost_display" ] && parts+=("$cost_display")
[ -n "$duration_display" ] && parts+=("$duration_display")
[ -n "$lines_display" ] && parts+=("$lines_display")
[ -n "$rate_display" ] && parts+=("$rate_display")
[ -n "$bat_display" ] && parts+=("$bat_display")

out=""
for part in "${parts[@]}"; do
  [ -n "$out" ] && out="$out | "
  out="$out$part"
done

echo "$out"
