# Engine API: dialogs, choices, subtitles and text strings

The Lua bindings S1's scripts use to run and read dialogs, the dialog choice block's layout, subtitles, and how a text agent takes its string from a dialog.
The executor behind these bindings is in [dialog-runtime](../dialog-runtime.md).

## Dialog bindings [EXE 0x70d0c0]

- `DlgRun(dlg, node)` returns the instance id, or -1.
  A child (choice, case) starts its chain; its input conditions take input ids.
- `DlgWait` and `DlgRunAndWait` release on the instance's finished callbacks: the chain's end (inside the dialog update, before the dialog-end callbacks) or `DlgStop(id)`.
  `DlgStop(id, false)` and a scene's RemoveAll don't fire them.
- `DlgEvaluateToNode(dlg, start, type, update)` runs a throw-away instance in mode 2 (mode 3 with update) up to the first visible node of the type.
  It fires no node or dialog callbacks, Exchanges and Scripts don't run, Exit halts mode 2, and Jumps count in every mode.
  It consumes a context id.
- `DlgGetChoices` entries hold "Choice ID", "Choice Object ID" (`dlg_id: N`), "First Line", "Dlog", and the choice's own "Choice Display Text" (raw) and "Choice Icon".
  "First Line" is a mode-2 evaluation to the first visible Exchange, giving its first line with directions stripped.
- `DlgExchangeGetChore(dlg, node)` resolves the node by the usual (dlg, name-or-id) resolution (0x517d50, 0x70a3f0) and dynamic-casts it to an Exchange. [EXE 0x710de0]
  When the cast works and its chore handle (+0xe0) loads, it returns the Chore's name (its `mName`, the file name) as a string, else nil.
  Ep102's SceneLoader.lua sums `ChoreGetLength` over a node chain's exchanges with it. [LOCAL SceneLoader.lua]
- `DlgGetCurrentNode`, `DlgGetCurrentDialog` and `DlgGetCurPlaybackController` read the leaf node through nested runs; the controller exists only for an Exchange, once played.
- `DlgPause` skips the instance and pauses its Exchange's controller and its Time conditions.
- The director's-comments stripper removes `[…]` pairs, then `{…}` pairs, taking the spaces around each beyond one (none kept after a full stop), then trims. [EXE 0x64a840]
- "First Line" and `SubtitleGetText` strip directions through 0x4375e0, which calls the stripper 0x64a840; each pair removal is `StripPairs` (0x434c70) with collapse. [EXE 0x4375e0, 0x64a840, 0x434c70]
- A dialog node table, as the Dlg* bindings return it, holds "Node ID", "NodeID", "Dlog" and "Type", the Symbol of the node's class name. [EXE 0x70bf90]

### User props of an object [EXE 0x710960, 0x7bb880, 0xa0c6a0]

- `DlgGetObjUserPropsValue(dlg, obj, key)` returns nothing for an object with no user props (DlgObjectProps flag 1 clear).
  0x710960 tests the flag with 0x7bb880 and, when it is clear, pushes nil and returns 0 results; Lua sees nil.
- The getter that would create the set (0x7bba20) is reached only through gated paths: the prop collector 0x642310, the DlgObjectProps save and copy methods, and DlgSetObjUserPropsValue. [EXE 0x7bba20, 0x642310]
  So a child shipped without user props has none at run time.
- The shipped game nevertheless offers the one S1 round that depends on a prop-less choice, which contradicts 0x710960 as traced; the mechanism is unknown. [INF] [FOOTAGE ep101 cs_bridgeEscape_8]
  A reading that matches the footage is the Choice class defaults (`module_dlgProps_Choice.prop` → `dialog_choice.prop`: "Choice - Index" 0, "Choice - Hidden" false). [INF]

#### The only S1 case: cs_bridgeEscape

- The round is env_wildernessMine `cs_bridgeEscape`, Choices `5f0909c57ca04e3f`, first child `b1dbcd3130cfacc1`. [LOCAL]
  Its props flags are 0 in every archive copy of the dlog. [LOCAL bytes]
- Its display text lives on its Conditional's cases, and registration's Evaluation B supplies it (see [dialog-runtime](../dialog-runtime.md) "Choices"). [LOCAL]
  It is "I'll be a gracious winner, but that's it." when `logic_game` b582ad64… is true (bridgeEscape_21), otherwise "Olivia and Axel wouldn't be cool with that." (bridgeEscape_22).
- "Choice Object ID" is the child itself: entry+0x78 is set from the child at 0x7c0fcf–0x7c0fdb, and 0x63b3b0 is `lea eax,[ecx+8]`. [EXE 0x7c0fcf–0x7c0fdb, 0x63b3b0]
  Reading through a case wouldn't help either, since the Case module chain has no "Choice - Index".
- With the traced nil values, GameDialog's choices callback dies in `InRange(nil, 1, kMaxChoices)` ("attempt to compare number with nil"; `luaV_lessequal` 0xa15370 and OP_LE are stock). [EXE 0xa15370]
  The dialog then runs into the round's idle Exchange (`cs_bridgeEscape_24`) and parks for good at Wait `2cdbfa2ea4944391`, whose duration class 2 never passes. [EXE 0x9c6aed]
- In the footage the round offers its choices and plays on to `cs_bridgeEscape_8` (Jesse's "Ha-ha."). [FOOTAGE ep101 cs_bridgeEscape_8]
  With the class defaults the round offers 4 choices with no ScriptError; the timeout default ("...") plays `cs_bridgeEscape_23`, the contextual pick plays `cs_bridgeEscape_22`, and both reach `cs_bridgeEscape_8`. [LOCAL replay]

## The dialog choice layout [LOCAL GameDialog.lua, Subtitle.lua, ui_dialog.scene, ui_subtitle.scene]

- The choice buttons are fixed slots in `ui_dialog.scene` under `ui_dialog_parent` (at 0).
  `ui_dialog_mouseParent` sits at y −3.183 with `ui_dialog_mouse1..4` at +0.55, 0, −0.55, −1.1.
  The timer bar sits under `ui_dialog_timerParent` at −4.7.
- The camera `cam_ui_dialog` (cam_ui.prop) sits at z 41 with Field of View 20 (a vertical 15° by the exe's 0.75 rule), as do the other `cam_ui` scenes.
- The number of choices picks slots; it never moves the block.
  SetChoices hides the unused buttons: with a mouse, 2 choices take slots 2 and 3 and 3 choices take slots 1–3, with the timeout default kept at 4 when the dialog has one.
- `SetParentPosition` runs when the choices show and on `Callback_OnSubtitleStateChange`, that is, a change of "Enable Subtitles" or "Subtitle Size" while a subtitle sequence is active.
  It does `AgentRestore(ui_dialog_parent)`, then y −= the timer bar's selection height (0.3) when the round has no timer, and y += `Subtitle_GetSelectionHeight()` when subtitles are enabled.
  A round has no timer when `mTimerControllerExchange` is nil: `Choices - Disable Dialog Idle`, or no playback controller.
- The subtitle's selection height is `ui_subtitle_text`'s Extents height, which the `ui_subtitle_textScale` chore sets from "Subtitle Size": 0.7 at size 0 (Extents Min y 0.55, Max y 1.25).
  So with subtitles on the whole block (choices and timer) moves up 0.7 units, about 37 px at 576 px of screen height.
  It doesn't depend on whether a line is showing.
- `ui_dialog_parent` y in Ep105 `cs_aidenThroneRoom_4` (4 choices, timed) is 0 with subtitles off and 0.7 with them on. [ORACLE ep105 cs_aidenThroneRoom_4]
- `ui_dialog_parent` y at the Ep101 treehouse first choice (4 choices, timed) is 0 off and 0.7 on. [ORACLE ep101 adv_forestTreehouse first choice]
- `ui_dialog_parent` y in Ep101 `cs_reubenChoice` (2 choices, timed) is 0.7 with subtitles on. [ORACLE ep101 cs_reubenChoice]
- `ui_dialog_parent` y in Ep105 `cs_makeADecision` (2 choices, untimed by Disable Dialog Idle) is 0.4 (−0.3 + 0.7). [ORACLE ep105 cs_makeADecision]
- The screen positions (`AgentGetScreenPos`) of the buttons and the timer bar agree with this layout to 4 decimals. [ORACLE ep105 cs_aidenThroneRoom_4]
- In an episode the screen is a forced 16:9 area (see [post](../visual/post.md) "Render area"), so the layout is the same fraction of that area at any window size.
  At 1024×768 the exe letterboxes to 1024×576 and draws the same frame scaled. [ORACLE harness]
- The subtitle line itself is `ui_subtitle_text` at y −5.4 in `ui_subtitle.scene` (same camera), bottom-aligned in its Extents.
  With the block moved up it sits under the timer bar.
- S1's default for "Enable Subtitles" (`project_general.prop`) is true. [LOCAL project_general.prop]
- The oracle's prefs.prop has "Enable Subtitles" false, so its frames show no subtitle and the choice block 0.7 units lower. [ORACLE harness]
  `GetPreferences()["Enable Subtitles"] = true` run as Lua turns subtitles on through Subtitle.lua's key callback, and the block moves on the next frame. [ORACLE harness]

## UI cameras [EXE 0x5f8300]

- A camera's "Camera Push" key changes flag +0x39 (the key's name is inferred). [EXE 0x5f8300] [INF]
  True calls 0x49bd20 → `Scene::PushCamera` 0x49b8c0. [EXE 0x49bd20, 0x49b8c0]
  False calls 0x49bda0, taken as the pop from the pairing. [EXE 0x49bda0] [INF]
- The UI scenes' cameras come from this key's value at scene setup. [INF]
- A scene's camera is the Chore layer's while it has one (see [scenes](scenes.md) "Cameras"), else the Lua layer's top.
- UI cameras are perspective; the engine has no orthographic camera. [EXE]

## Subtitles [EXE 0x626e20, 0x6d9fe0]

- `Chore::Play` makes a Subtitle per LanguageRes resource (LanguageRes meta-op 3, 0x626e20), with ids from 1, skipping live ones.
- The Subtitle periodic (ahead of the DlgManager) calls the create callback when the line's window starts and the destroy callback when it ends.
  Destroy also runs synchronously when the chore's controller dies.
  Hidden lines ("Hide Subtitles", "Is Silent") and lines whose stripped text is empty call nothing.
- The setters replace their slot with the global resolved now; callbacks are threads with the id.
- `SubtitleGetText` is stripped; `SubtitleGetLangResID` is a decimal string.
- `SubtitleBindDisplayAgent(id, agent)` links the agent's Text2 to the subtitle's resource controller (Subtitle +0x18), which then paces the text's playback (see [text](../visual/text.md), Percent To Display). [EXE 0x72c900, 0x6da180, 0x6dad20]
  `SubtitleUnbindDisplayAgent` clears the link whatever it held. [EXE 0x72c9f0]
  Both need the subtitle and the agent to resolve.
- The Subtitle object is made at 0x6d9600 and cleared by ClearController (0x6da4d0), which the controller's death runs through its +0x90 list (0x6d93f0). [EXE 0x6d9600, 0x6da4d0, 0x6d93f0]
- A subtitle is hidden when its resource has "Hide Subtitles" (flag 4), or "Is Silent" (flag 0x10) on a chore that isn't Exchange-generated. [EXE 0x6d9710]
- The begin-sequence callback runs only when no speaker is active and the subtitle isn't hidden. [EXE 0x6d9ed0]
- The old Dialog System's `[0xdd5b10]` read is the branch at 0x62f6c9. [EXE 0x62f6c9]

### The dialog instance of a line [EXE 0x626ef0, 0x6daa64, 0x72b1f0]

- While an Exchange or a Chore node plays its chore, `DlgManager+0x40` holds the playing instance's id, else −1.
  For an Exchange that is 0x96e258 → its Chore::Play → the reset at 0x96e34d, and for its generated chore 0x96e3d9/0x96e548. [EXE 0x96e258, 0x96e34d, 0x96e3d9, 0x96e548]
  For a Chore node it is 0x96991c/0x9699d2. [EXE 0x96991c, 0x9699d2]
- A LanguageRes added then tags the chore's controller with a `dialog_instance` property; the subtitle keeps it at +0x28 (−1 without), and `SubtitleGetDlgInstanceID` returns it (nil for −1).
- So an Exchange's lines answer the id `DlgRun` returned, and a Lua `ChorePlay`'s lines answer nil. [ORACLE ep102 cs_mapActivated]
  In Ep102 `cs_mapActivated` the line's id was 52, equal to `Dialog_GetCurrentID()`. [ORACLE ep102 cs_mapActivated]
- GameDialog.lua's `ActivateChoice` uses it: a choice (clicked or timed out) waits while the current subtitle is the running dialog's, unless the choice has `Choice - Interrupt`, so the line finishes before the choice jump retires its Exchange. [LOCAL GameDialog.lua]
  It waits only for the line that was current when the choice was made; see [Q-dialog-choice-cuts-overlapping-lines](../../../quirks/Q-dialog-choice-cuts-overlapping-lines.md).
- The old Dialog System's `[0xdd5b10]` path in 0x62f640 never runs in S1; it would give 0. [EXE 0x62f640]

## Text agents' strings [EXE 0x9ba7c0, 0x6d2550, 0x6d2b40]

- Screen-oriented text (Text Orientation 0) draws in 3D scenes too: its anchor goes through the scene's camera. [EXE 0x6d3f1d]
  Ep104's item-placement tooltips (`ui_crafting_promptLookAt`, "Look At" + the item name, set by ItemPlacement.lua) are Screen texts on agents of the cottage basement. [LOCAL ItemPlacement.lua]
- A module_text2 agent shows its dialog text when that is non-empty, else "Text String".
- The dialog text is the first visible Text node that a throw-away mode-3 evaluation reaches from the first node named "Text Dialog 2.0 Node Name" (a Symbol; no `dlg_id:`) in the agent's own "Text Dialog 2.0 File", never another dialog.
  The evaluation takes one context id, and case scripts and `Dialog_OnCaseNodeBegin` run in it.
  The Text node's landb `mText` is used raw (no prefix, no stripping).
- Resolution is lazy: a File or Node Name change marks it dirty, and the next layout (drawing, or `TextGetExtents` synchronously) resolves it.
  A "Text String" change keeps it.
  Lua never sees it: `TextGet` and `AgentGetProperty` read the property.
- Each resolve evaluates a dialog and so takes a dialog instance id. [EXE]
- The tutorial notifications use this: ui_notification's text agents carry File = ui_episode.dlog, Notification.lua sets only the node name, and the case picks the PC text by `Input_UseCursor()`. [LOCAL Notification.lua]
- The source string is chosen at 0x9baa17: the dialog text when non-empty, else "Text String". [EXE 0x9baa17]
