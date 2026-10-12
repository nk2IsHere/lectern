---
name: goal-editor
description: Far-future goal — a full editor for MCSM chores and gameplay with good UX; keep converted formats (Lua scripts, chores, flow graphs) editable and round-trippable
type: project
---

The user said on 2026-10-12, when choosing to store scripts as bytecode: "one of the very far future goals would be to have a full editor of chores/gameplay of mcsm with good ux, we'd have to figure out how to work with lua files".

**Why:** the port isn't only for playback. Eventually people should be able to edit scenes, chores and game logic.

**How to apply:**
- Prefer formats a tool can read, edit and write back: typed JSON, our flow format, glTF. Avoid baking data into forms only the runtime understands.
- **Lua:**
  - shipped scripts stay decrypted bytecode (faithful, proven identical);
  - the runtime also loads `.lua` source through the stock compiler, so an edited script can replace any chunk;
  - decompiled source (unluac) is kept as the editing starting point;
  - equivalence of edited or decompiled code is checked with differential traces, the same engine calls and results as the original.
- When a design choice would make editing harder later, note it in the spec and pick the editable option if fidelity doesn't suffer.

Related: [[decision-sp4]], [[decision-faithful-re-custom-flow-format]].
