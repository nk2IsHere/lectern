# REPORT — Text2: how a text agent picks its string (S1 GameApp.exe)

Scope: the `module_text2.prop` component (`RenderObject_Text2`, RTTI `.?AVRenderObject_Text2@@`) and its text-layout object. Covers how the keys "Text String", "Text Dialog 2.0 File" and "Text Dialog 2.0 Node Name" turn into the string that gets laid out and drawn.

Tags: [EXE addr] = read from the disassembly; [LOCAL] = slice data or an earlier report; [INFERRED] = not proven.
Raw dumps (off-repo): `/Volumes/external/mcsm-data/research/2026-10-13/text2/` (callbacks.txt, 9ba7c0_resolve.txt, 7ccbd0_runner.txt, layout.txt, measure.txt, lua_text.txt, regs_raw.txt, chains.txt).

## Headlines

1. **The dialog searched is always the agent's own "Text Dialog 2.0 File" value.** It is never the game scene's dialog, never "every loaded dlog", and never the DlgManager's running dialog. With no file, nothing is searched and "Text String" is shown.
   - Notification sets only the node name, but the File is still set, as data. Each `ui_notification_*Text` agent's scene props in `ui_notification.scene` set "Text Dialog 2.0 File" = `ui_episode.dlog` [LOCAL json/scene/ui_notification.scene.json; key CRC 519d69bcc2a25b10 = crc64("text dialog 2.0 file")].
   - Their parent `ui_text.prop` sets `ui_text.dlog`, and `module_text2.prop` sets a null handle [LOCAL json/prop].
   - `tut_navigation`, `tut_walkFast` and `choice_axel` are named nodes of **ui_episode.dlog**. In env_forestTreehouse they appear only inside script text [LOCAL flows; CRC search in chains.txt].
2. **The node name is not looked up as a Text node. It is evaluated.**
   - The component runs the same synchronous throw-away evaluation as `DlgEvaluateToNode`, from the named node, in **mode 3**, with a "first visible **Text** node" finder.
   - It then takes that DlgNodeText's LanguageResProxy text.
   - The tutorial nodes are Start → Conditional (input-mode cases) → Text, so the text depends on `Input_UseCursor()` and similar checks at resolve time.
3. **Precedence:** the resolved dialog text wins whenever it is non-empty. "Text String" is used only when the resolved text is empty [EXE 0x9baa17–0x9baa25].
4. **Lua never sees the resolved text.** `TextGet` and `AgentGetProperty("Text String")` return only the property. `TextGetExtents` lays out the resolved text, and it forces the resolution (and its side effects) synchronously.

## 1. Keys, callbacks and state

**Registration.** The RenderObject_Text2 key binding starts at 0x6d2ca0 [INFERRED start]. It registers callbacks through PropSet_AddKeyCallback 0x428960 [LOCAL names.tsv]:
- "Text String" (0xc46964) → **0x6d2ad0** [EXE 0x6d2d82/0x6d2dda];
- "Text Dialog 2.0 File" (0xc4c9c0) → **0x6d2550**, typed Handle<Dlg> (vtable 0xc4c4cc) [EXE 0x6d2dfa/0x6d2e52];
- "Text Dialog 2.0 Node Name" (0xc4c9a4) → **0x6d2b40** [EXE 0x6d2e72/0x6d2eca];
- 35 more style keys follow (regs_raw.txt).

After registration, 0x42c6a0 pushes the current values into the callbacks [EXE 0x6d3c42; semantics LOCAL sp3d/REPORT-bridge, sp4e/REPORT-freewalk].

**State.** The callbacks write into the layout object T at RenderObject_Text2 (R) +0xbc:

| T field | Meaning | Written by |
|---|---|---|
| +0x58 String | "Text String" | 0x6d2ad0: if different, assign; T+0x74 = 0; R+0xb4 = 0; R+0xb8 = 1 [EXE 0x6d2afc–0x6d2b22] |
| +0x9c Handle<Dlg> | "Text Dialog 2.0 File" | 0x6d2550 → 0x6d4a60: if the handle differs, assign; **T+0xd8 = 1**; T+0x74 = 0. Then R+0xb8 = 1 [EXE 0x6d4a97–0x6d4ac4, 0x6d25ae–0x6d25b7] |
| +0xa0 String | "Text Dialog 2.0 Node Name" | 0x6d2b40: if different, assign; **T+0xd8 = 1**; T+0x74 = 0; R+0xb8 = 1 [EXE 0x6d2b73–0x6d2b9b] |
| +0xbc String | resolved dialog text (cache) | only 0x9ba7c0 |
| +0xd8 byte | dialog-text dirty | only the two dialog setters (and measure save/restore, §4) |
| +0x74 byte | layout valid | cleared by text setters; set by layout 0x9bc0e0 |

"Text Key Agent Name", "Text Key Name" and "Text Key Format String" are referenced only by the module-default builders (0x80ecc7–0x80ed07, 0x80f60b–0x80f62e). No Text2 callback reads them.

The legacy RenderObject_Text (module_text.prop) has its own 2.0 key callbacks (0x7b6240 → 0x7b31f0, 0x7b6292 → 0x7b40d0). They are out of scope: ui_text.prop agents are Text2.

## 2. The resolve rule (0x9ba7c0, called only from layout 0x9bc0e0 at 0x9bc25a)

Layout runs only when T+0x74 == 0. It calls 0x9ba7c0 for the source string, then the markup pass 0x9f9520 [EXE 0x9bc10d, 0x9bc25a–0x9bc260]. 0x9ba7c0 does the following:

1. **Re-resolve only if T+0xd8 is set.** It clears the flag and empties T+0xbc [EXE 0x9ba7ed–0x9ba816].
2. Stop, keeping the empty cache, if any of these holds:
   - the Dlg handle is null;
   - the dlg can't be made resident (0x40de10 on-demand load);
   - the node name is empty (T+0xb0 == 0) [EXE 0x9ba818–0x9ba852].
3. `ctx = DlgContext(hDlg, mode 3, null, null)` (0x7d0bc0) [EXE 0x9ba867–0x9ba898]. This consumes **one instance id**, even if the name is not found later [LOCAL REPORT-rules Q8 / REPORT-api-dialog B.3].
4. Criteria are the defaults from 0x8470e0: TestType 1, thresholds 1/1, DefaultResult 2, Flags 0 [EXE 0x8470e0–0x8470fa]. The call 0x846fe0(0xc) adds class **12 = Text** [EXE 0x9ba8d2–0x9ba8db].
5. `Symbol(nodeName)` (0x43a850): case-insensitive CRC64. There is no "dlg_id:" parsing and no child fallback [EXE 0x9ba8e3–0x9ba8ed].
6. `DlgManager[0xdf8304]`(0x55a6f0) runs 0x7ccbd0(ret, ctx, emptyHandle, &crit, &name, 1):
   - **Dlg choice:** the handle argument is a copy of the constant at 0xdd4830 [INFERRED empty handle]. It equals that constant, so the context's dlg (ctx+0x1c = the text's File) is used [EXE 0x7ccc0f–0x7ccc65].
   - **Name lookup:** FindNodeByName 0x5436a0 finds nodes of every type, not folders or children, and returns the first in file order [EXE 0x7ccd05; LOCAL REPORT-rules Q3]. Not found → empty result [EXE 0x7cce05–0x7cce16].
   - **Run:** if found, it calls 0x7cc950 → **0x7cb940** with the node id (0x63b3b0), null child 0xe02a38 and flag 1. The runner sets mode = 2 + 1 = **3** [EXE 0x7ccd19–0x7ccda8, 0x7cc97f–0x7cca16, 0x7cbaca–0x7cbade].
   - **Finder:** stop-on-first (0xdd6704).
   - **Result:** {DlgNode*, Handle<Dlg>} via 0x5424d0 [EXE 0x7cbb4f–0x7cbbbb].
7. The node is cast with `__RTDynamicCast` DlgNode 0xd8c8bc → DlgNodeText 0xd9e3b0. If that succeeds, `T+0xbc = LanguageResProxy(node+0xe0).GetText(1, 0)` (0x55a2c0) [EXE 0x9ba96a–0x9ba9c1].
8. **Return:** `&T+0xbc` if its length (T+0xcc) is non-zero, else `&T+0x58` ("Text String") [EXE 0x9baa17–0x9baa25].

### Which dlog (Q2)

The only dlg used is T+0x9c, the "Text Dialog 2.0 File" value as the property chain resolves it: scene props → prop parents (ui_text.prop = ui_text.dlog) → module_text2.prop (null). There is no fallback to the scene's dialog, other dlogs or the running dialog.

**If the File is null:** no evaluation happens, no instance id is used, and "Text String" is drawn.

**Treehouse case:** the ui_notification texts have File = ui_episode.dlog from their scene props. ui_episode.dlog holds:
- `tut_navigation`: Start cc7f4c07a91f3dec;
- `tut_walkFast`: Start fa0c9fc6dd594955;
- `choice_axel`: Start 4a35670205e5d878.

### Mode-3 semantics that matter here

[LOCAL REPORT-api-dialog B.5–B.6, REPORT-executor Q4]
- The Start node is not matched (class 11); the walk follows `mNext`.
- A Conditional takes the first visible case in child order, running the case visibility scripts. The case chain then runs nested in the same mode.
- In mode 3 the Conditional also does count++ and NoteExecuted(case), and fires the type-23 callback `Dialog_OnCaseNodeBegin` [LOCAL Dialog.lua:75].
- The first visible Text node is recorded and the walk stops.
- Start, Conditional and Text each increment `id_execution_count_map`.
- Invisible nodes are never found.

**Slice chains** [LOCAL chains.txt]:

| Name | Path | Result |
|---|---|---|
| `choice_axel` | Start → Text | 367046736 |
| `tut_navigation` | Start → Cond{`Input_UseCursor()` → Cond{`not Input_UseTouch()` → Cond{`IsPlatformAppleTV()` → 367046916; else → 367046852}; Touch → 367046867}; controller → 367046864} | mouse 367046852 / pad 367046864 |
| `tut_walkFast` | same shape | mouse 367046909 / pad 367046906 (AppleTV 367046917, touch 367046912) |

All of these ids are in ui_episode_english.landb with alias 0 and an empty prefix. The pad strings contain inline `<name.d3dtx:-20>` image markup.

## 3. Node → text (Q3)

- **Accepted node type:** only DlgNodeText (class 12), the first visible one reached by the evaluation. Exchange lines are never used: an Exchange is class 4, so it is passed through, not matched. A named node that is itself a Text node is its own result.
- **Text source:** node+0xe0 LanguageResProxy, GetText(1,0) 0x55a2c0:
  - 0x55a090 resolves the LanguageRes;
  - 0x625b20(…, 0) returns LanguageResLocal +0x1c = `mText`;
  - if missing, it returns the empty string 0xd89320 [EXE 0x55a2c0–0x55a362, 0x625b20–0x625bab; LOCAL REPORT-api-dialog A, REPORT-api-rest C4].
- **Formatting:** raw `mText`, with no prefix (that is GetPrefix 0x55a200) and no director-comment strip. Markup is interpreted later by 0x9f9520.
- **When it re-evaluates:** only after the File or Node Name changes, at the next layout.
  - A "Text String" change keeps the cache.
  - An input-device change does not re-pick the case.
  - HideNotification's `PropertyRemove(kTextNode)` reverts the name to "". If RemoveKey notifies the key callback [INFERRED], the next layout shows "Text String".

## 4. Lua visibility (Q4)

- There is no TextGetText binding in S1 [LOCAL lua_bindings.tsv].
- **`TextGet`** 0x730020 returns the "Text String" property, or nil [EXE 0x730080–0x7300f7]. `AgentGetProperty("Text String")` is the same property. Notification texts therefore read "" while they show the tutorial text.
- **ClickText** re-derives the text with `DlgGetTextNodeText`, a direct lookup that returns "" for a Start-named node.
- **`TextGetExtents`** 0x732f00 → 0x6d2670. If R+0xb8 is set, it runs 0x6d1ff0 → 0x9bc0e0 → 0x9ba7c0 [EXE 0x6d2679–0x6d26b3]. It therefore measures the resolved text, and any pending evaluation runs synchronously inside the call, with all its side effects.
  - The other trigger is vtable slot 1, 0x6d2760 (vtable 0xc4c450) [per-frame caller INFERRED].
- **`TextGetWidth` / `TextGetHeight(agent, str)`** with a non-empty `str` call 0x6d2bd0 [EXE 0x731d6f, 0x7319ff]:
  1. save the state, clear the Dlg and set Text String = `str` (0x6d54f0);
  2. take the extents;
  3. restore (0x6d55d0).
  - The restore re-dirties +0xd8, so the agent's text re-evaluates on its next layout: a new instance id, and the case scripts run again.
  - Without `str`, they measure the current text [EXE 0x731d1b–0x731d54].

## Open

- The per-frame caller of vtable slot 1 0x6d2760.
- Whether PropertyRemove fires the Text2 key callback.
- The markup grammar of 0x9f9520.

## Implementation checklist (Dart)

- [ ] Per-agent Text2 state: textString, dlg, nodeName, resolved, dialogDirty, layoutDirty. Apply the initial values from the prop chain (ui_notification texts → ui_episode.dlog).
- [ ] Key callbacks:
  - "Text String": if changed, set it and mark the layout dirty only;
  - "Text Dialog 2.0 File" / "Text Dialog 2.0 Node Name": if changed, set it, set dialogDirty, and mark the layout dirty.
- [ ] `sourceString()` (lazy):
  - if dialogDirty: clear it and set resolved = "";
  - if the dlg is loaded and the name is non-empty: consume one instance id (DlgContext mode 3) **before** the lookup, FindNodeByName (the first node, nodes only), and if found evaluate in mode 3 with a first-visible-Text finder. For a Text result, resolved = landb mText (raw; "" if missing);
  - return resolved if non-empty, else textString.
- [ ] Reuse the DlgEvaluateToNode evaluator with the mode-3 side effects: case visibility scripts, Dialog_OnCaseNodeBegin, NoteExecuted(case), count++ on Start, Conditional and Text.
- [ ] Resolve at the first of TextGetExtents, TextGetWidth or TextGetHeight (synchronous) or the per-frame text update. No re-resolve on input-device changes.
- [ ] TextGet and AgentGetProperty return only the property. TextGetExtents measures the resolved text. TextGetWidth/Height(agent, str) measure str with the dlg cleared and then restored, leaving dialogDirty set.
- [ ] Treehouse expectations:

| Node | Mouse | Pad |
|---|---|---|
| `tut_navigation` | 367046852 | 367046864 |
| `tut_walkFast` | 367046909 | 367046906 |
| `choice_axel` | 367046736 | 367046736 |
