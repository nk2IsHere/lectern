# AgentDuplicate (S1 GameApp.exe): binding, Scene::DuplicateAgent, child recursion

Read-only RE. Raw dumps (off-repo): `/Volumes/external/mcsm-data/research/2026-10-12/sp4e/D2/` (`binding.txt` 0x77c5b0, `dup.txt` 0x4a4790, `addinfo.txt` 0x4a41a0, `copykeys.txt` 0x42d9a0, `uniq.txt` 0x497ea0, `attach.txt` 0x6b1ff0).

Tags: [EXE addr] read in code; [LOCAL] game data / unluac view; [INFERRED]; [PRIOR] REPORT-api-rest / REPORT-engine.

**Signature** [EXE 0x77ca69, ret 0x2c]: `Scene::DuplicateAgent(this = target scene, out Ptr<Agent>, Ptr<Agent> src, String* name, String* baseName, bool b3, bool b5, bool b6, bool b7, Ptr<Node> parentNode, lua_State* L, int renamerIdx)`. b4 only selects `parentNode`; arg 1 is passed twice (as `name` and `baseName`).

## Q1. The binding: AgentDuplicate(newName, src [, b3, b4, b5, b6, b7 [, scene [, renamer]]]) 0x77c5b0

| Arg | Read when | Conversion | Default |
|---|---|---|---|
| 1 newName | always | `lua_tolstring` (numbers converted; nil/table/bool → `""`) [0x77c5fe, 0x77c7b7/0x77c8c0] | `""` = name automatically (Q3) |
| 2 src | always | `LuaToAgent` 0x5225a0 | — |
| 3–7 b3..b7 | nargs ≥ k | `lua_toboolean` [0x77c650–0x77c6cf] | false |
| 8 scene | nargs ≥ 8 | `LuaToScene` 0x51b8d0 | src's scene (agent+0x54), also for nil/unresolvable [0x77c74d] |
| 9 renamer | nargs ≥ 9 | stack index only, no type check [0x77c735] | none |

Flags (traced into 0x4a4790):
- **b3** children: duplicate the agents attached under src's root node (Q3) [0x4a55f1].
- **b4** keep parent: only when target scene == src's scene [0x77c782], `parentNode` = src node+0x64 (its current parent node, possibly a bone) [0x77c790]: the copy attaches to the same agent/node with src's **local** transform. Else null.
- **b5** copy scene props: src's S own keys (overwriting), then "Scene: Transient" = true [0x4a5281–0x4a53dc].
- **b6** all class props: keep every class prop as a parent; without it only the first [0x4a4d91 → 0x4305e0; AddParent loop 0x4a5257].
- **b7** template: only when src agent+0xb1 is set (from a referenced scene, 0x49d3e0); a no-op for ordinary scenes [INFERRED].

Nil (settop(0), ScriptError) [0x77cb6c–0x77cb89]: src not found; no scene; **target scene inactive** (scene+0x30, 0x4a4822 — unlike AgentCreate); the new name is a live agent anywhere (`Agent::Find(Symbol)` 0x4ec9d0, case-insensitive) [0x4a4966]; no class props / the first won't load [0x4a4c76, 0x4a4d2e]; AddAgentInfo or creation null [0x4a51f1, 0x4a5525] (no rollback). A failed child (and subtree) is skipped silently.

## Q2. Scene::DuplicateAgent 0x4a4790

1. **Name** [0x4a4881–0x4a4949]: non-empty `name` as given; else a renamer if present (Q3); else 0x497ea0: `baseName .. "_" .. srcName`, then `…1`, `…2`, … until `Agent::Find` misses. Then the global uniqueness check; a renamer's result is not made unique.
2. **Class props** [0x4a4a07 → 0x4ece70]: direct parents of src's S minus sets with flag 0x10000, in a `std::set` ordered by the **unsigned 64-bit Symbol CRC** (high dword first) [0x430fc0 / 0x4906c0]. The smallest is the primary prop (AddAgentInfo; 0x49a0f0's "flags 0x2 → its parents" rule); with b6 the others are appended (`AddParent(h, 0, 1, 0, 0)`) ascending [0x4a5257]. The scene-file parent order is not kept.
3. **b7 && src+0xb1** [0x4a4a25–0x4a4c68]: the first class prop with flag 0x1 = T; the class props become T's parents minus 0x10000; with b5 T's own keys are copied before S [0x4a52e3–0x4a5335].
4. **Transform** [0x4a4da5–0x4a51ae]: with `parentNode` src's current **local** (node+0x1c quat, +0x2c pos); without, src's current **world** (+0x3c/+0x4c, refreshed if stale). With b5, overwritten by S's "Scene: Location Info" (step 6).
5. **AgentInfo**: `Scene::AddAgentInfo(name, prop, pos, rot, transient = 1, hidden = 0, idleRemap = empty)` [0x4a51de; 0x4a41a0] in the target scene: new → defaults (0x49c570), transform into Location Info, Transient = true, Start Visibility = true, prop as parent, **appended to the tail** of the AgentInfo list [0x4a4429–0x4a4451]; existing (same Symbol) → keeps its place, only transform, Transient and parents rewritten [0x4a448b–0x4a45a1].
6. **b5 copy** [0x4a533a–0x4a53dc]: `Agent_GetSceneProps(src)` 0x4ecd40 = S (AgentInfo+0x40), not R; 0x42d9a0(S, 0, 0, null, overwrite = 1): S's own keys only (incl. Start Visibility, Location Info, overrides); then "Scene: Transient" = true.
7. **Attachment** [0x4a53e3–0x4a54ed]: Location Info read back; with `parentNode`: mAttachmentAgent = the node's owner agent name (node+0x60, 0x4ad680), mAttachmentNode = the node's name Symbol (+0x10; a root's = the agent-name Symbol [INFERRED]; the resolver 0x6d8de0 falls back to the root); without: unattached. Transform kept.
8. **Create and set up synchronously**: `Scene::CreateAgentFromInfo` 0x49cd40 + `AgentSetupPendingProcess` 0x4ee940 [0x4a54f9/0x4a54fe], as AgentCreate: init, setup callbacks (main pcalls), the Location Info attach, a full callback flush — once per agent, a parent before its children exist.
9. Not touched: "Scene: Attached/Attach Agent/Attach Node"; "Idle Agent Remap" not set.

## Q3. Child recursion (b3) 0x4a55f1–0x4a5826 (call 0x4a57b3)

- src's **root node's direct children** (node+0x68, next +0x70), **newest-attached first** (head insert 0x6b23dc–0x6b23ec); nodes owned by src skipped [0x4a5640]; bones not descended (agents on src's bones are not duplicated).
- Child call: `DuplicateAgent(owner(child), name = "", same baseName, b3, b5, b6, b7, parentNode = the new agent's root (newAgent+0x50), L, idx)`: children always re-attach to the duplicate's root with their local transform (S's with b5), same target scene, depth-first pre-order.
- **Renamer** per agent before creation [0x4a4897–0x4a48f8]: push the renamer and the src name (case kept), `pcall(1, 1)` (0x5121e0, no handler), the result to a String by 0x516d70 (string/number via tolstring, numbers `%.14g`; anything else via a nested `luaL_tolstring`: nil → "nil"), `settop(-2)`. Synchronous, cannot yield. Exe quirk on error: the name becomes `tostring(renamer)` and the settop pops arg 9 (not reached by shipped scripts). The renamer also names the top-level copy when arg 1 is nil/"" (ChoreUtilities.lua:311).
- Without a renamer: `baseName .. "_" .. childSrcName` (+ numeric suffix); a top level of `""` gives `"_" .. srcName`.
- Order: parent create + setup (flush) → child 1 (renamer, create, setup, flush, its children) → child 2 …

## Q4. Return

settop(0), the new agent's table (0x522570 + 0x4f1410) [0x77cb10–0x77cb46]; nil + ScriptError on failure; 1 result. Inside the call: renamer pcalls, per-agent setup callbacks and flushes; new AgentInfos visible at once to SceneGetAgents. Transient = true: scene close deletes them.

## Q5. Clone.lua deepcopy

Call [LOCAL Clone.pseudo.lua:103]: `AgentDuplicate(name, template, true, false, true, true, true, scene, renamer)`; renamer: `name .. gsub(childName, gsub(templateName, "_reference", ""), "")`, recording `childNameMapping`. Then `.template` fields, `.PlayChore` on ui_button.prop agents, and Clone's `AgentHide(clone, true, true)`.

ui_header.scene [LOCAL]: AgentInfo order ui_header.scene, cam_ui_header, ui_header_header, ui_header_reference, ui_header_subheader. ui_header_reference: ui_parent.prop, Start Visibility false, Extents (±5.75, ±0.25, 0), unattached; ui_header_header: ui_textMenu.prop, "Header", Text Width 18, attached identity; ui_header_subheader: ui_textMenu.prop, "Subheader", Text Width 32, Text Alignment Vertical 1, attached at (0, −0.35, 0). The reference's child list is [subheader, header] [INFERRED].

Expected `Clone("ui_menuPause_header", "ui_header_reference", "ui_header.scene", "ui_menuPause.scene")` (ui_menuPause active), appended in order: **ui_menuPause_header** (ui_parent.prop, S keys: Start Visibility false, Extents, Transient true; unattached at the origin; starts hidden; set up before its children) → **ui_menuPause_header_subheader** (ui_textMenu.prop, "Subheader" keys, attached to ui_menuPause_header at (0, −0.35, 0)) → **ui_menuPause_header_header** ("Header", identity). Then `AgentHide(clone, true, true)`.

## Implementation checklist (Dart)

- Arguments as Q1; renamer kept on the stack until after the duplicate.
- Nil + ScriptError: src missing; no scene; target inactive; name live anywhere; no loadable class props.
- parentNode = b4 && target == src.scene ? src's parent node : null.
- Name: given; else renamer (pcall, tostring rules, not made unique); else `baseName_srcName` + suffix.
- Class props: src's S parents minus flag 0x10000, by unsigned CRC64 ascending; the first primary (flag-0x2 rule); the rest only with b6.
- Transform: parentNode ? src's local : src's world; b5 → S's Location Info.
- AgentInfo: new → appended to the tail, Transient = true, Start Visibility = true; existing → rewrite transform/Transient/parents in place.
- b5: S own keys copied (not R), then Transient = true.
- Location Info attach = parentNode ? (owner, node Symbol) : unattached.
- Create + set up at once (callbacks, attach, flush) before children.
- b3: root children newest-first, skip src-owned and bone-attached; recurse ("" name, same baseName, flags, scene, renamer; parent = the new root); failed children skipped.
- Return the agent table.
- Open: a root node's name Symbol = the agent-name Symbol [INFERRED]; the [subheader, header] order depends on attach order at activation [INFERRED]; AgentHide's third argument not traced.
