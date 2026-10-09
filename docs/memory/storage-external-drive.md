---
name: storage-external-drive
description: Extracted and converted game data goes on /Volumes/external (exFAT USB, ~458 GB free); the internal disk has only ~6 GB free
type: project
---

As of 2026-10-09 the internal disk is 100% full (6.2 GB free). The user chose `/Volumes/external` for extracted and converted data. It is an exFAT volume on USB, 466 GB, about 458 GB free.

Access: macOS privacy control (TCC) blocked the volume until the user granted VS Code "Removable Volumes" access on 2026-10-09. Reading and writing now work, and no restart was needed. If "Operation not permitted" comes back, check that setting again.

The drive already holds unrelated user data (e.g. `Sims3Launcher.app`). Keep everything of ours under `/Volumes/external/mcsm-data/` and never touch anything else on the volume.

**Measured 2026-10-10: the drive writes at only ~0.9 MB/s** (`dd` of 200 MB took 231 s; reads are fast). Writing the S2 catalog took 169 s there versus 6 s on the internal disk. Bulk conversion output (sub-project 2, many GB) will be bottlenecked by this. Raise it with the user, who should check the drive, cable or port, or pick faster storage, before running converters at scale.

**Why:** the internal disk can't hold 20+ GB of data. Flutter (~3 GB) also has to fit somewhere.

**How to apply:** take output paths from config/CLI flags, never hard-code them. exFAT has no symlinks, no Unix permissions, is case-insensitive, and uses large clusters. So don't rely on symlinks, file modes or case-only name differences, and avoid writing one tiny file per asset when a packed file would do. Don't write large outputs to the internal disk. Related: [[game-files-and-archives]].
