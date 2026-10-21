---
name: status-ci-paused
description: GitHub Actions is paused (both workflows disabled) since 2026-10-21 because the account's included minutes ran out; landings rely on the local gate
type: project
---

User, 2026-10-21: "You have used 100% of the Actions minutes included for the nk2IsHere account - please pause using actions."

The `native` and `player` workflows in nk2IsHere/mcsm were disabled with `gh workflow disable`. No run was queued or running at that point; every recent run on main had passed. Pushes to main no longer start CI.

**Why:** each landing pushed main and started the player workflow (the Linux/Windows builds and the arm64 build-only job), and sometimes the native one too. About 15 runs in two days used up the included minutes.

**How to apply:**
- Landings rely on the local gate (`data/work/coordinator/land-gate.sh`), which builds and tests only on macOS. The Linux/Windows build and the cross-arch checksum check ([[decision-portable-float]], [[status-players-linux-windows]]) are not checked while CI is off.
- For a change on those paths, check it on the Linux workstation or in the Windows VM by hand.
- Re-enable with `gh workflow enable native` and `gh workflow enable player` only when the user says the minutes are back.
