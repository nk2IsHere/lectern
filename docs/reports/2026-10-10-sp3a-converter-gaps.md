# SP3a: converter gaps for the runtime (2026-10-10)

The slice now carries what the runtime plans (3b–3f) read:
- **Bone-group membership.** `telltale` `Joint.resourceGroups` (`mResourceGroupMembership`) is written per joint into the slice's skeleton JSON. Jesse's joints carry `AG_*` groups. The chore mixer's bone masks use them (REPORT-chores §7).
- **Project banks.** The slice reads `_Project.soundeventbankmap` (`{Minecraft: [Master Bank, Master Bank.strings, Common, Common Streaming]}`, loaded globally) and converts those banks too. The strings bank keeps its own handling. A slice with no bank map gets a manifest `warnings` entry.
- **Audio records.** `.ambience` and `.soundeventbankmap` are written as typed-JSON records (`json/ambience/`, `json/soundeventbankmap/`).
- **Mixer graph in `events.json`:**
  - **Effects** carry `parameters` (PMEF), `properties` (automation and modulators) and `bypass`.
  - **Sends** carry their `level` and are listed per bus as `sends`.
  - **Sidechain effects** in bus chains are a new effect kind (`sidechain`). S1's 4 sit in Master Bank, which is the dialog ducking.
  - **A bank-level `mixer`** holds every bus no event owns, plus VCAs and sidechains.
  - **Snapshot events** carry `snapshot` `{priority, entries, blending, resolutionMethod, intensity, properties}`.
  - S1 and S2 still resolve with 0 problems.

## Treehouse (Ep101, male Jesse)

- **Result:** 2,713 converted, 0 failed, 89 unresolved; 19 s; 1.2 GB. (Re-sliced after the review fixes; converter tag `3a`. Unresolved was 91 before the 2h naming fix: 10 of those refs are now named but outside the boot, and 23 are unnamed.)
- **Banks:**

  | Bank | Events | Mixer |
  |---|---:|---|
  | 101 | 696 | none; 2 event returns (the Echo returns of `sfx_bigGhast_moan` / `_scream`) |
  | 101 Music | 124 | — |
  | 101 Streaming | 58 | — |
  | Common | 1,525 | — |
  | Common Streaming | 0 | — |
  | Master Bank | 180 | 84 GBUS + 2 RBUS + 1 MBUS, 9 VCAs, 4 sidechains |

  0 problems in every bank.
- **Coverage:** all **154** event symbols the slice's records reference now resolve to a converted bank: Common 124, 101 13, Master Bank 9, 101 Music 5, 101 Streaming 3. Before 3a, the 124 in Common had no bank.

## Review fixes

The final review found four problems, all fixed with tests:
- **Event return buses:** an RBUS that feeds an event's master track is that event's return (`events[].returns`). It used to be filed as a mixer bus. S1 has 5 of them (101: 2, 102: 3); S2 has none.
- **PMEF type 1 is an INT:** it is now read as an i32 (FMOD_DSP_PARAMETER_TYPE_INT). Read as f32, these values came out as denormals. The slice's `events.json` files hold 16,370 INT values: pan modes, speakers, rolloff, EQ slope.
- **The bank map never fails the slice:** each of these is a manifest warning:
  - an absent, unreadable, wrongly typed or empty map;
  - a listed bank the mount lacks.

  An unreadable map used to abort the slice with no manifest. The logic is `projectBanks()` in `tools/mcsm/lib/src/bank_map.dart`.
- **Snapshot targets:** the mixer bank (an MBUS no event uses as its master track) must define every snapshot entry target (S1 2,352/2,352; S2 691/691). Other banks' snapshots target Master Bank objects and aren't checked.

## Deferred (rulings)

- **`.probe` (LightProbeData):** the reader fails (trailing bytes). It moves to plan 3e, which needs the probe SH.
- **`.style` (StyleGuide):** the reader fails (block end mismatch). Style idles are off in the treehouse (`Style Idles On` = false).
- **`_TOON_NORMAL`** is already in the GLBs; the runtime reads it (3e).

## Docs

`docs/formats/narrative.md`:
- resolved chore and prop key names;
- the dialog enums;
- the choice-timer mechanism;
- a pointer to the runtime chore semantics.
