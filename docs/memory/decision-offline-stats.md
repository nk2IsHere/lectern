---
name: decision-offline-stats
description: The port is offline — PlatformIsConnectedToInternet always false (offline stats popup at episode ends), not the exe's google DNS check; our own stats/cross-play servers are a much-later option
type: project
---

User, 2026-10-27, when the ep108 agent found that the PC exe's PlatformIsConnectedToInternet resolves www.google.com (so an online PC shows the stats cube at every episode's end): "checking google. nice solution xd. anyways, doesnt have to be faithful and we'd rather ping stat servers to check for online/offline status. maybe we reimplement stat and crossplay servers as a later option? like *later*. for now we're offline".

**Why:** Telltale's stats servers are dead, so the online path only shows a cube that can't refresh. The user prefers a clean offline port now, and real servers of our own later.

**How to apply:**
- PlatformIsConnectedToInternet stays false: the offline stats popup at episode ends. No DNS lookup, no --online switch.
- This is a deliberate deviation, not a fidelity bug. Don't "fix" it toward the exe.
- Later (after porting): our own stats and cross-play servers; the online check pings them. Tracked as mod-list row 18 ([[decision-mod-patch-list]]).
