#!/bin/bash
# hc-update.sh [--apply]: bring hc (herdr-core) on the Mac and every connected machine to the latest release.
# Without --apply it only reports who is behind. Remote machines are updated the staged way
# (runcove docs/onboarding-a-development-machine.md § Joining hc), NEVER with `hc machine update`:
# each machine downloads its own build, checks the tarball sha256 from latest.json, and the user hc runs as
# there (office user on wrapper VMs, root on bifrost/jbrown-dev) updates its own ~/.local/bin/herdr-core.
set -uo pipefail
L=$(curl -fsS --max-time 30 https://releases.herdr.dev/core/latest.json) || { echo "CHECK cannot read latest.json"; exit 1; }
v=$(printf '%s' "$L" | jq -r .version); echo "latest $v"
mac=$(hc --version 2>&1 | awk '{print $2}')
if [ "$mac" != "$v" ]; then
  [ "${1:-}" = --apply ] && { timeout 300 hc update --version "$v" </dev/null 2>&1 | tail -2; } || echo "[mac] behind: $mac"
else echo "[mac] ok $mac"; fi
hc machine ls --json </dev/null | jq -r '.machines[] | "\(.name) \(.version) \(.state)"' | while read -r m mv st; do
  [ "$st" = connected ] || { echo "[$m] CHECK $st"; continue; }
  [ "$mv" = "$v" ] && { echo "[$m] ok $mv"; continue; }
  [ "${1:-}" = --apply ] || { echo "[$m] behind: $mv"; continue; }
  arch=$(timeout 60 hc exec --on "$m" -- uname -m </dev/null 2>/dev/null | tr -d '\r\n'); [ "$arch" = arm64 ] && arch=aarch64
  url=$(printf '%s' "$L" | jq -r ".targets[\"linux-$arch\"].url"); sha=$(printf '%s' "$L" | jq -r ".targets[\"linux-$arch\"].sha256")
  before=$(hc ls --json </dev/null | jq -c "[.terminals[].address | select(startswith(\"$m/\"))] | sort")
  stage="set -e; d=\$HOME/.local/share/herdr-core-staging; mkdir -p \$d; cd \$d; curl -fsS --max-time 120 -o t.tgz $url; echo '$sha  t.tgz' | sha256sum -c - >/dev/null; tar -xzf t.tgz herdr-core; chmod 755 herdr-core; ./herdr-core --version"
  out=$(timeout 300 hc exec --on "$m" -- sh -c "$stage" </dev/null 2>&1)
  case "$out" in *"$v"*) ;; *) echo "[$m] CHECK staging failed: $out"; continue;; esac
  timeout 240 hc exec --on "$m" -- sh -c '$HOME/.local/bin/herdr-core update --from $HOME/.local/share/herdr-core-staging/herdr-core' </dev/null >/dev/null 2>&1
  sleep 10
  now=$(timeout 60 hc exec --on "$m" -- sh -c '$HOME/.local/bin/herdr-core --version; ps -eo user=,comm= | grep -c "^root .*herdr-core"' </dev/null 2>&1 | tr '\n' ' ')
  after=$(hc ls --json </dev/null | jq -c "[.terminals[].address | select(startswith(\"$m/\"))] | sort")
  timeout 60 hc exec --on "$m" -- sh -c 'rm -f $HOME/.local/share/herdr-core-staging/t.tgz $HOME/.local/share/herdr-core-staging/herdr-core; rmdir $HOME/.local/share/herdr-core-staging' </dev/null >/dev/null 2>&1
  [ "$before" = "$after" ] && tl=same || tl="CHECK terminals changed: $before -> $after"
  echo "[$m] updated: $now| terminals $tl"
done
