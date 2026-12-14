---
name: rotate-claude
description: Use when Jeremy runs /rotate-claude or asks to move the other agents/offices to another Claude account (cswap), e.g. after a usage limit. Picks the next free account or the one he names, switches every hc machine to that account's setup token, restarts sessions stuck on the limit, and brings hc (herdr-core) up to date on every machine.
---

# Rotate Claude accounts across the offices

Run from Jeremy's Mac (only it reaches every machine through `hc`). Scripts do the work; read their
one-line-per-machine output and act only on `CHECK` lines. Every call: `</dev/null`, a timeout.

S=~/.claude/skills/rotate-claude/scripts

1. **Pick the account.** If Jeremy named one (`max01`, `personal`, `gg`...), the label is `<name>-tok`.
   Otherwise `$S/accounts.sh pick` gives the label with the most 7-day headroom (both windows under 80%, accounts disabled on the Mac left out);
   `$S/accounts.sh` shows the whole table. Usage is read from the Mac's own logins, so it is the same
   account the remote tokens draw on. If `pick` prints nothing, every account is spent: tell Jeremy the
   earliest reset from the table and stop.
2. **Rotate.** `$S/rotate.sh <label>` (timeout 600). It switches every connected machine except those in
   `rotate.conf` (API-billed bifrost; the cove-01 host; jbrown-dev, gg-ops's machine, rotates with the rest since 14 Dec 2026) to the **setup-token slot** of that name, never a login,
   disables the other slots, then sends a carry-on prompt to each Claude session showing the usage-limit
   screen. The Mac itself is not touched: Jeremy switches his own session; say which account it is on.
   - A machine without that token gets a copy from one that switched to it (`ok (copied <label> from <donor>)`;
     Jeremy, 11 Dec 2026). The token goes export | import through `hc` and is never printed. `CHECK switch: NO SLOT
     … no machine has it` or `CHECK copy … failed` means no copy was possible: tell Jeremy (he mints it with
     `cswap add-token`).
   - `CHECK blocked/error, not on the limit screen`: `hc read <terminal> | tail -20` and say what it waits on
     (often a permission prompt). Don't answer another office's prompt.
3. **hc.** `$S/hc-update.sh` reports who is behind the latest release. If anyone is, run
   `$S/hc-update.sh --apply` (timeout 600). It updates the Mac with `hc update` and each machine the staged way
   (never `hc machine update` on an office VM: it starts a stray root server). A `CHECK terminals changed`
   line needs a look.
4. **Record it**: one beads memory, key `runcove-jeremys-mac-accounts-<YYYY-MM-DD>-<label>`, saying who asked,
   the account, the machines switched, sessions nudged, CHECKs, hc versions; then `bd dolt commit`.
5. Tell Jeremy in a few lines: account, machines ok / CHECK, sessions restarted, hc version.

Change a machine's handling (skip it, add one) in `rotate.conf`, not in the scripts.
