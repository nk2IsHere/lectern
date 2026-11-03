# Dialogs and language databases

This file covers the `.dlog` class `Dlg` (nodes, links, conditions and rules) and the `.landb` class `LanguageDB` (lines and their voice).
The exe's dialog executor is in [dialog runtime](dialog-runtime.md); the shared wire rules are in [archives](archives.md) "Shared serialization rules".

## Dialog (`.dlog`, class `Dlg`)

S1 Dlg a9817ccf, DlgNode 3342ae29. [LOCAL]

```
Dlg: DlgObjIDOwner; TaskOwner; String mName; i32 mVersion; DlgObjID mDefFolderID; LanguageDB mLangDB (empty in MCSM);
     u32 mProjectID; Symbol mResourceLocationID; i32 mChronology; Flags; DependencyLoader<1>; PropertySet mProdReportProps;
     JiraRecordManager (empty); bool mbHasToolOnlyData;
     tail: u32 nFolders × DlgFolder; u32 nNodes × {u64 crc64(nodeClass); node}; bool toolFlag
DlgNode base: DlgObjIDOwner (id); DlgVisibilityConditionsOwner{bool mbDiesOff; Flags; DlgDownstreamVisibilityConditions;
     String mScriptVisCond (Lua); Rule if flags&1}; DlgObjectPropsOwner{Flags; &1 user, &2 production, &4 tool PropertySets};
     TaskOwner; DlgNodeLink mPrev; DlgNodeLink mNext; Symbol mName; Flags; i32 mChainContextTypeID
DlgNodeLink = {DlgObjIDOwner target; i32 mRequiredCCType}
DlgChild = {DlgChainHead{own id; DlgNodeLink first}; Symbol mName; vis; props; DlgNodeLink mParent}
Child/condition sets: u32 n × {u64 crc64(class); object}
```

### Node classes and their extra members [LOCAL]

- Start: a PropertySet; its `mName` is the entry name.
- Exchange: f32 priority; `Handle<Chore>` (the performance chore); DCArray<{i32 id; i32 type}>; and a DlgLineCollection holding landb ids.
- Text: LanguageResProxy{u32 id}.
- Choices: the choices (DlgChild plus conditions), a pre-choice and a post-choice.
- Conditional: cases.
- Logic: a Rule.
- Script: Lua text, `blocking`, `executeOnRetire`.
- Jump: target link or name; target class (name / parent / after-parent-wait); behaviour (jump / jump+return / return); choice transparency; visibility; Handle<Dlg>.
- Idle: Handle<Chore>, transition time, slot.
- Wait: conditions.
- Chore: handle, i32, loop.
- Sequence: elements, playback mode, criteria.
- Marker, Notes, Exit.
- Parallel exists only in S1.
- CancelChoices (`i32 mCancelGroup`) and StoryBoard (`Symbol mStoryBoardImage`) exist only in S2: DlgNodeCancelChoices is in 4 S2 dlogs and DlgNodeStoryBoard only in `env_rivalTown.dlog`; how the exe runs them is in [s2/dialog](../s2/dialog.md).

### Conditions and rules [LOCAL]

- Conditions: `DlgConditionInput` (empty: the player's pick), `DlgConditionTime{i32; f32 seconds}`, `DlgConditionRule{Rule}`.
- `Rule{String name; String runtimePropName; Flags; LogicGroup conditions, actions, else; String agentCategory}`.
- `LogicGroup{i32 op; Map<String agent, LogicItem>; DCArray<LogicGroup>; i32; i32; String}`.
- `LogicItem{PropertySet (key → value); String; Map<Symbol,bool> negate; Map<Symbol,int> comparison; Map<Symbol,int> action}`.
- A rule's action items set their values on the agent the map key names, so an AnimOrChore value there is played on that agent. [LOCAL env_templeHubInterior.dlog]
  `env_templeHubInterior.dlog` sets Jesse's `Walk Animation - Forward` to `skM1_move_minecraftGMWalkSlow.anm`.
  Without that clip the WalkAnimator's forward velocity is 0 and DirectControl never moves him.

### Graph [LOCAL]

- Folders hold children; a child's `mLink` points to its chain's first node, a `DlgNodeStart`.
- Nodes chain through `mNext`.
  The end-of-chain sentinel id is `0x988d0903f713877b`, the same constant in every dlog.
- Every link carries `mRequiredCCType` 1, 2 or 3; its meaning is not known.
  The dialog walk checks it at 0x7d0520 against [0xc56ab0]; that check is untraced. [EXE 0x7d0520] [INF]
- Choices use DlgConditionInput plus a `Choice Display Text` LanguageResProxy user prop, or `Choice - Default`.
- Consequences are Logic-node actions setting properties on agents such as `logic_game` (e.g. `'1 - Build Choice' = 1`), plus Script nodes running Lua (Notification_ShowChoice, Checkpoint, Game_EndScene, …).
  Conditions read those properties back.

### Runtime semantics [EXE]

The executor is in [dialog runtime](dialog-runtime.md); in brief:
- comparison codes 0–4 (=, <, >, ≤, ≥, agent against item) and action codes 0–2 (set, add, subtract);
- a Conditional takes the first visible case in child order, and with no match the chain continues;
- `mbDiesOff`: a node dies once `NoteExecuted`, kept in `all_dlg_state`;
- choice transparency is never read at run time.

Our flow format, converted from these dlogs, is in [flow](../port/flow.md).

### Enums [SRC TelltaleToolLib Dialog.h] [LOCAL treehouse dlog]

| Enum | Values |
|---|---|
| JumpTargetClass | 1 by name, 2 parent, 3 after-parent-wait |
| JumpBehaviour | 1 jump, 2 jump+return, 3 return |
| Wait DurationClass | 1 timed, 2 indefinitely |
| Idle OverrideOption | 1 use defaults, 2 override |
| ChainContext | 1 unspecified, 2 action, 3 data |

### How a Choices node runs [LOCAL dlog data and GameDialog.lua] [INF]

1. After a Choices node the chain continues with an Idle Exchange, then a `Wait` (indefinitely).
2. `GameDialog.lua` sets the choice timer to the time left on that Exchange's controller; the default choice (`Choice - Default`) fires when the timer ends.
3. Picking a choice runs its chain, then the post-choice chain: an Idle-null ("Killer"), then a class-3 Jump to the node after the Wait.

### Census over all S1 dlogs [LOCAL]

| Node type | Count |
|---|---|
| Exchange | 9545 |
| Start | 4650 |
| Logic | 3703 |
| Jump | 2698 |
| Script | 2568 |
| Idle | 1714 |
| Text | 1482 |
| Conditional | 1406 |
| Notes | 1140 |
| Wait | 1059 |
| Choices | 959 |
| Marker | 552 |
| Sequence | 181 |
| Exit | 66 |
| Chore | 27 |
| Parallel | 2 |

`env_forestTreehouse.dlog` has 289 nodes; its entry starts are `cs_*`, `use_*` and `logic_*`, and its performance chores are named `env_forestTreehouse_<start>_<n>.chore`. [LOCAL]

## LanguageDB (`.landb`)

S1 LanguageDB 6f73c173, LanguageRes aaacec83. [LOCAL]

```
LanguageDB: [b]UID::Owner; [b]UID::Generator; [b]Map<u32, LanguageRes>; [b]LocalizationRegistry{Map<Symbol,int>; Map<int,Symbol>};
            Flags; u32 mProjectID; [b]DCArray<ProjectDatabaseIDPair>
LanguageRes: Symbol mResName (=crc64("<id>.lang")); u32 mID; u32 mIDAlias; Handle<Animation>; Handle<SoundData>;
             DCArray<LanguageResLocal>; f32 mLengthOverride; LanguageResLocal mResolvedLocalData; EnumRecordingStatus; Flags
LanguageResLocal: String mPrefix (speaker); String mText; LocalizeInfo{Flags}
debug section: per entry {"<id>.lang", "<anm or ''>", "<wav or ''>"}, then registry strings
```

### Line to voice [LOCAL]

- A line plays `<mID>.wav` (FSB5) and `<mID>.anm` (lip sync), unless its own `Handle<Animation>` / `Handle<SoundData>` are non-zero.
  Those point at another line's recording, e.g. line 367345683 → `367076671.anm/.wav`, so the handles are resolved first.
  22 of the treehouse's 256 lines use them.
- Reused takes carry explicit handles, and the debug section spells them out.
- Flags: 1 synthesized, 2 ignore text lipsync, 4 hide subtitles, 8 voiced, 16 silent, 32 no animation.
- The gender variant comes from the enabled localization set, under the same file names.
- The landb references no chores; a line's timing lives in the Exchange's performance chore as a LanguageRes resource.
