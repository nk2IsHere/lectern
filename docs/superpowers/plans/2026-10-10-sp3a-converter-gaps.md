# SP3a — Converter Gaps for the Runtime Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The slice carries everything the runtime (plans 3b–3f) reads:
- skeleton bone-group membership, for chore masks;
- the project's global banks, Common and Common Streaming, which hold 121 of the 151 events the slice triggers;
- `.ambience` and `.soundeventbankmap` records;
- an events JSON with the mixer graph: effect parameters, effect and bus automation, sends, sidechains and snapshot entries.

**Architecture:**
- **`telltale`:** `Joint` gains `resourceGroups`.
- **`slice_job`:**
  - writes those per joint;
  - takes banks from the scene and from the project bank map;
  - emits the two record kinds.
- **`fmod_bank`'s resolver** adds effect `parameters` and `properties`, a bank-level `mixer` section (every bus, return, VCA and sidechain), and per-snapshot `snapshot` data.

**Spec:** `docs/superpowers/specs/2026-10-10-sp3-runtime-design.md` (plan row 3a). Evidence:
- `research/2026-10-10/sp3/REPORT-audio.md` ("Converter fixes needed first", mixer table);
- `REPORT-chores.md` §7 (resource groups);
- `docs/formats/visual.md` (Skeleton: `[b]Map<String,float>` resource-group membership);
- `docs/formats/fmod-bank.md` (PMEF, SEFB, SCEF, SNAB, PROP layouts).

## Global Constraints

- No game data in the repo, and slice output only on the drive. Pure Dart; `fmod_bank` keeps no runtime dependency on `telltale`.
- New JSON keys are camelCase; existing keys don't change.
- The project bank map is read from the episode-scoped mount (2h). Its banks are added to the scene's banks, without duplicates.
- Deferred, with a ruling:
  - `.probe` (LightProbeData) and `.style` (StyleGuide) records: their readers fail today. The probe goes to plan 3e; styles stay off in the treehouse (`Style Idles On` = false).
  - `_TOON_NORMAL`: already in the GLBs; the runtime reads it (3e).

## Review Focus

1. **A joint whose membership map is empty, or a skeleton with no groups:** `resourceGroups: {}`, with no crash, and the mixer treats it as "no group" (3b).
2. **The bank map missing or empty in the episode mount:** the scene's banks only, with a warning in the manifest; not a failure.
3. **Effect parameters of type 3 (blob) or 2 (bool)** come out typed in JSON and stay lossless.
4. **A snapshot entry targeting an object the bank doesn't define** (the targets often live in Master Bank): kept with its GUID; a problem only in Master Bank itself.
5. **Duplicate banks** (a scene bank that is also global) are converted once.

---

### Task 1: Skeleton resource-group membership

**Files:**
- Modify: `packages/telltale/lib/src/assets/skeleton_info.dart` (`Joint.resourceGroups: Map<String,double>`, parsed from each entry's membership map); `tools/mcsm/lib/src/slice_job.dart` (skeleton JSON writes `'resourceGroups'` per joint).
- Test: `packages/telltale/test/assets/skeleton_info_test.dart` and the gamedata skeleton test; tool slice test (`skeletonBytes` support for groups).

- [ ] **Step 1: Failing tests.**
  - A synthetic skeleton with membership `{AG_Face: 1.0}` on joint 1 → `joints[1].resourceGroups == {'AG_Face': 1.0}`.
  - Gamedata: Jesse's skeleton has more than 0 joints with groups, and their names start with `AG_`.
  - Tool: the slice skeleton JSON has a `resourceGroups` key on every joint.
- [ ] **Step 2: Run them.** FAIL.
- [ ] **Step 3: Implement.** Read the membership map where `SkeletonInfo` currently skips it. Keys are Strings, per visual.md. Then write it out.
- [ ] **Step 4: Run them again.** PASS; telltale and tool suites green.
- [ ] **Step 5: Commit.**

### Task 2: Project banks and audio records in the slice

**Files:** `tools/mcsm/lib/src/slice_job.dart` (bank set; asset kinds `ambience` and `bankmap` as typed-JSON records under `json/ambience/` and `json/soundeventbankmap/`), tool tests.

- [ ] **Step 1: Failing tests.** A fake install where:
  - `_Project.soundeventbankmap` lists `{Minecraft: [Master Bank, Common]}`;
  - the scene's banks list `101`.

  Assertions:
  - the slice converts the `101`, `Master Bank` and `Common` banks;
  - Master Bank is converted once;
  - `json/soundeventbankmap/_Project.soundeventbankmap.json` and `json/ambience/x.ambience.json` exist;
  - without a bank map, the manifest has a `warnings` entry and the slice is still `0 failed`.
- [ ] **Step 2: Run them.** FAIL.
- [ ] **Step 3: Implement.**
  - Banks = scene banks ∪ every list in `mBankMap`, since the game loads them globally (`mbLoadAllBanksGlobally`), plus the existing strings bank handling.
  - Emit the records with the existing JSON mirror.
- [ ] **Step 4: Run them again.** PASS.
- [ ] **Step 5: Commit.**

### Task 3: Events JSON — the mixer graph and snapshots

**Files:** `packages/fmod_bank/lib/src/model/events.dart`, plus its tests (`test/model/events_test.dart`, `test/support/event_bank.dart`).

**Interfaces** (all additions to `ResolvedEvents`):
- Effects in `bus(...)` gain `parameters` (PMEF `[{type, value}]`, with the blob as hex), `properties` (automation/modulators on the effect, via `properties('BEFF'|'PEFF'|'SEFF', guid)`) and `bypass`.
- `ResolvedEvents.mixer`:
  - `{buses: [bus(...) for every GBUS/RBUS/MBUS not owned by an event's master track or tracks], vcas: [...], sidechains: [{guid, active, targets}]}`;
  - each bus also carries `sends` (from SEFF entries in its effect chain: `returnBus`, `level`).
- Snapshot events gain `snapshot: {priority, entries: [{id, target, propertyIndex, value}], blending, resolutionMethod, intensity}`, plus the snapshot's own `properties` (intensity automation).

- [ ] **Step 1: Failing tests.** Extend the synthetic event bank:
  - a BEFF (dspType 28) on master track `mb`, with PMEF `[(0, 1.5), (2, true)]` and a PROP 1000 controller on parameter `pB`;
  - an SEFF on `gb` sending to an RBUS `rb` at level 0.7;
  - an SCEF targeting `gb`;
  - snapshot `S`'s SNAB with one entry `{id 9, target rb, propertyIndex 1000, value 0.5}`.

  Assertions:
  - the effect's `parameters` and `properties[0].automation` are present;
  - `mixer.buses` contains `rb` with no owning event, and a `sends` entry from `gb`;
  - `mixer.sidechains` has its target;
  - snapshot `S` carries its entry;
  - `problems` stays empty.
- [ ] **Step 2: Run them.** FAIL.
- [ ] **Step 3: Implement.** Mirror the existing `bus()` and `properties()` code; no new schema.
- [ ] **Step 4: Run them again.** PASS. Gamedata events tests: S1 and S2 still have 0 problems, and the tallies are unchanged.
- [ ] **Step 5: Commit.**

### Task 4: Re-slice, docs

- [ ] Re-slice the treehouse:
  - the banks include Common and Common Streaming;
  - `0 failed`;
  - the counts of events now resolvable through `event_symbols.json` cover the 121 Common events. Use `research/2026-10-10/sp3/audio/sound_census.py` to compare.
- [ ] `docs/formats/narrative.md`: the resolved key names from REPORT-chores (`Walk Animation - Forward/Idle/Idle Face`, `Chore Resource- Targeted Blocking Agent Names`, `Chore Resource Property- Clip Resource Filter`, `Struggle - Scrubbable Chore`, `Chore Scrubber - Chore`, `Sound3d: Draw Min/Max Spheres`), and the Jump/Wait/Idle enums plus the choice-timer mechanism from REPORT-scenario.
- [ ] Write the report `docs/reports/2026-10-10-sp3a-converter-gaps.md` and the memory `status-sp3a.md`, then commit.
