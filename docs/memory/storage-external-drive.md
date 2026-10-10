---
name: storage-external-drive
description: Extracted and converted game data goes on /Volumes/external (exFAT USB, ~458 GB free); the internal disk has only ~6 GB free
type: project
---

As of 2026-10-09 the internal disk is 100% full (6.2 GB free). The user chose `/Volumes/external` for extracted and converted data. It is an exFAT volume on USB, 466 GB, about 458 GB free.

Access: macOS privacy control (TCC) blocked the volume until the user granted VS Code "Removable Volumes" access on 2026-10-09. Reading and writing now work, and no restart was needed. If "Operation not permitted" comes back, check that setting again.

The drive already holds unrelated user data (e.g. `Sims3Launcher.app`). Keep everything of ours under `/Volumes/external/mcsm-data/` and never touch anything else on the volume.

**Write speed:** on 2026-10-10 the drive wrote at only ~0.9 MB/s because of a bad cable. After the user swapped the cable it measured **~725 MB/s** (500 MB written and synced in 0.69 s), and the S2 catalog to the drive took 7 s instead of 169 s. If writes are slow again, suspect the cable or port first.

**Why:** the internal disk can't hold 20+ GB of data. Flutter (~3 GB) also has to fit somewhere.

**How to apply:** take output paths from config/CLI flags, never hard-code them. exFAT has no symlinks, no Unix permissions, is case-insensitive, and uses large clusters. So don't rely on symlinks, file modes or case-only name differences, and avoid writing one tiny file per asset when a packed file would do. Don't write large outputs to the internal disk. Related: [[game-files-and-archives]].
