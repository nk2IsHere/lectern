# FMOD strings bank `STDT` layout: research report (2026-10-10)

> **Provenance.** This is a research agent's report. The layout is folded into `docs/formats/audio.md` ("Strings bank `STDT`"), which is the authoritative copy.
> - The parser is `research/2026-10-10/audio/stdt_layout.py`; run it with `python3 -I`.
> - The extracted string tables stay off-repo (the scratchpad).
> - FModBankParser @b7cfcfc (Apache-2.0) was read as a reference only; no code was copied.

## Result

`STDT` is a serialized radix tree (`StringTable_RadixTree_24Bit`) whose regions all carry their own sizes, so no scanning is needed. The same layout fits S1 (API 1.06.02, FMT (63, 59)) and S2 (1.09.04, FMT (88, 86)), and the parse consumes both chunks exactly (394,806/394,806 and 227,381/227,381 bytes).

**X16 varint:** read a u16 `v`. If `v & 0x8000`, read a second u16 `h`; the value is `(v & 0x7FFF) | (h << 15)`. Otherwise the value is `v`.

| Field | Meaning |
|---|---|
| u32 | type: 1 = 24-bit radix tree. Type 0 (32-bit) has never been seen; reject it. |
| X16 | `(nodeCount << 1) \| 1` |
| u16 | node size = 8 |
| node[nodeCount] | `{u32 key, u32 child}`: key = `(lowercase(first label byte) << 24) \| labelOffset` (0xFFFFFF = no label, and then the top byte is 0); child = `(childCount << 24) \| x` |
| X16 | `(stringCount << 1) \| 1` |
| u16 | GUID size = 16 |
| guid[stringCount] | GUIDs by string index, in Windows layout (u32 LE, u16 LE, u16 LE, 8 bytes), sorted ascending |
| X16 | label pool size (the 4-byte form occurs) |
| u8[size] | label pool: NUL-terminated path fragments |
| X16 + u24[n] | `leafNode[stringIndex]` (n = stringCount) |
| X16 + u24[n] | `parentNode[node]` (n = nodeCount); the root's parent is 0xFFFFFF |

**Node fields:** in `child`, if `childCount > 0` the children are nodes `x .. x+childCount−1`. If `childCount == 0` the node is a leaf, and `x` is its string index.

**Two ways to resolve paths:**
- **top-down** (path → GUID): walk the child blocks, joining labels;
- **bottom-up** (GUID → path): binary-search the GUID in the sorted table, go to `leafNode[i]`, follow `parentNode` to the root, and join the labels in reverse.

**Tree rules** (all asserted):
- Node 0 is the unlabelled root.
- Child blocks are allocated depth-first.
- Siblings are sorted by raw (case-sensitive) label bytes, and their lowercased key bytes are unique.
- A path that is a prefix of another ends in a label-less leaf that sorts first (`bank:/101` alongside `bank:/101 Music`).
- No node has exactly one child.
- Each label is used once, and the pool is covered exactly.

**Location:** `STDT` sits inside `LIST(PROJ)`, after an empty `SNDH` and before an empty `STBL`. It has a RIFF pad byte when its size is odd (S2).

## Verification

| | Strings | event | snapshot | bus | bank | vca |
|---|---:|---:|---:|---:|---:|---:|
| S1 | 8,799 | 8,498 | 175 | 87 | 30 | 9 |
| S2 | 5,342 | 5,221 | 76 | 27 | 18 | 0 |

- **Both resolution directions agree**, and the output matches the earlier heuristic decoder byte for byte.
- **Bank GUIDs:** the first 16 bytes of each shipped bank's `BNKI` map to `bank:/<file name>`, 30/30 in S1 and 14/14 in S2. Example: `Master Bank.strings` = {981d20d4-717b-4c42-8649-8afef1f30698}.
- **Event GUIDs:**
  - All 8,498 S1 `event:/` GUIDs appear in some bank's `LIST(EVNT)/EVTB`.
  - Snapshots are also stored as EVTB entries.
  - Some EVTB GUIDs have no string: 294 in S1 and 14 in S2. These are probably nested events (inferred).
- **S2 `SoundEventName` pairs:** `crc64("{guid}")` is immediately followed by `crc64(path minus "event:")` 1,298 times (96 distinct events). The path is exactly the one the table gives, with 0 conflicts. This confirms the S2 `mEventDisplayName` rule.

## Proven vs inferred

**Proven** by exact consumption, the asserted invariants and the cross-checks: every region, its order and size; the X16 encoding; the element sizes; the node fields; the meaning of the key's top byte; the leaf and parent arrays; the tree-order rules; and the GUID sort.

**Inferred:**
- The low bit of each list header (always 1) means "one shared element size follows". The parser asserts it.
- The key byte exists for case-insensitive child lookup.
- The GUIDs are sorted to allow binary search.
- Non-ASCII labels have never been seen.
