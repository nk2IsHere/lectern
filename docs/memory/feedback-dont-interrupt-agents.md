---
name: feedback-dont-interrupt-agents
description: Don't interrupt a working agent with status or measurement requests; let it finish the implementation, and ask for reports only once the work is complete
type: feedback
---

User, 2026-10-26, after the coordinator asked the engine agent for a Vulkan vs GLES table mid-implementation (and asked the user where they had seen Vulkan being slower): "don't ask such stuff, or ask it to be done when vulkan implementation is 100% compliant, right now this is the priority - get it very stable and running, and fast".

**Why:** a report round mid-implementation takes the agent off the work that matters, and the numbers are stale by the time the implementation is done.

**How to apply:**
- While an agent is implementing, send only decisions, user rules and real blockers. Not "send me a status table" or "measure X for me".
- Measurement and comparison reports belong at the end of the work: completeness, stability and speed first. Agents measure what they need to make their fixes.
- When the user remarks on something (e.g. "Vulkan looks slower"), answer from what's known and pass the concern on as part of the agent's goal ("make it fast"), not as a reporting task. Don't send questions back to the user about where they saw it.
- Related: [[feedback-autonomy]], [[feedback-perf-focus]], [[decision-vulkan-desktop]].
