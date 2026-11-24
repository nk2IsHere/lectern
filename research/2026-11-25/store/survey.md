# Track C's survey: the live slices by content

Step C1 of the [prismarine project plan](../../../docs/superpowers/specs/2026-11-24-prismarine-project-plan.md).
`hash_slices.py` hashed every file of the 15 live slices (S1's eight episodes and the treehouse, S2's five and the
treasure room) with SHA-256 on 2026-11-25; `summarize.py` reads the list. The list itself is data
(`$MCSM_DATA/evidence/store/hashes.tsv`, 950,422 files).

## What a store keeping each content once holds

| | In the slices | Each content once |
|---|---|---|
| S1 | 23.13 GB | 16.30 GB |
| S2 | 58.59 GB | 39.74 GB |
| Both | 81.72 GB | 56.02 GB (31 % less) |

- The two seasons share almost nothing: 0.01 GB of content is in both.
- 367,612 distinct contents in 950,422 files.
- The plan's lower bound (same path and size) was 15.9 GB; by content it is 25.7 GB. The slices also grew since its
  count (S1's KTX2 textures, S2's cooked caches).

By folder, the largest (GB in the slices, then each content once):

| Season | Folder | Slices | Once |
|---|---|---|---|
| S2 | textures | 22.06 | 16.43 |
| S2 | cooked | 9.88 | 6.66 |
| S2 | json | 6.49 | 3.77 |
| S1 | json | 6.44 | 5.44 |
| S1 | audio | 5.35 | 3.98 |
| S2 | audio | 5.26 | 2.74 |
| S1 | animations | 4.49 | 3.27 |
| S2 | meshes | 4.42 | 3.48 |
| S1 | textures | 4.13 | 1.68 |
| S2 | shaders | 4.12 | 2.78 |
| S2 | animations | 3.15 | 1.99 |

## What a store addressed by path would mix up

- 23,068 paths hold different contents in different episodes of one season: S1's animations (5,628) and textures
  (5,473), S2's shaders (2,614), meshes (2,086) and cooked files (2,058), and both seasons' json. The same name is
  not the same asset across episodes (an episode's own version of a clip, a texture or a per-scene pool).
- 33,857 contents sit under more than one path (1.70 GB), which a store by path would keep twice.

So the store is addressed by content, and each episode keeps the map from its own paths to contents.

## What reads the slices

- The player, the runtime and the look open slice files by path: about 123 places in 47 files of `packages/*/lib`
  and `apps/*/lib` build `$slice/<path>`.
- An episode that stays a tree of its own paths, each a link to its content in the store, keeps every one of them as
  it is. The design follows from that ([spec](../../../docs/superpowers/specs/2026-11-25-game-tree.md)).
