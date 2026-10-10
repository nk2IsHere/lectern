---
name: storage-external-drive
description: Extracted and converted game data goes on /Volumes/external (exFAT USB, ~458 GB free); the internal disk has only ~6 GB free
type: project
---

As of 2026-10-09 the internal disk is 100% full (6.2 GB free). The user chose `/Volumes/external` for extracted and converted data. It is an exFAT volume on USB, 466 GB, about 458 GB free.

Access: macOS privacy control (TCC) blocked the volume until the user granted VS Code "Removable Volumes" access on 2026-10-09. Reading and writing now work, and no restart was needed. If "Operation not permitted" comes back, check that setting again.

The drive already holds unrelated user data (e.g. `Sims3Launcher.app`). Keep everything of ours under `/Volumes/external/mcsm-data/` and never touch anything else on the volume.

**Write speed:** on 2026-10-10 the drive wrote at only ~0.9 MB/s because of a bad cable. After the user swapped the cable it measured **~725 MB/s** (500 MB written and synced in 0.69 s), and the S2 catalog to the drive took 7 s instead of 169 s. If writes are slow again, suspect the cable or port first.

**APFS image for builds:** exFAT can't hold xattrs, so macOS writes `._` sidecar files that commonly break Xcode code-signing. An APFS sparse bundle stored on the drive avoids that: `hdiutil create -type SPARSEBUNDLE -fs APFS -size <max>` under `mcsm-data/`, then `hdiutil attach -nobrowse`. A probe on 2026-10-10 mounted it as APFS, and `codesign -s -` plus `codesign -v` passed on a binary built inside it. The image grows only as it is used (1 GB max took 20 MB). **In use since 2026-10-10:** I recommended this to the user and said I'd go ahead unless they objected; they had not answered. The image is `mcsm-data/toolchain.sparsebundle` (40 GB max), mounted at `/Volumes/mcsm-toolchain` with `hdiutil attach -nobrowse /Volumes/external/mcsm-data/toolchain.sparsebundle`. It holds:
- Flutter 3.47.7 stable, arm64, in `flutter/`, SHA-256 checked against releases_macos.json;
- the pub cache (`PUB_CACHE=/Volumes/mcsm-toolchain/pub-cache`).

Remount the image after a reboot or replug. Deleting the one sparsebundle removes all of it.

**Why:** the internal disk can't hold 20+ GB of data. Flutter (~3 GB) also has to fit somewhere.

**How to apply:** take output paths from config/CLI flags, never hard-code them. exFAT has no symlinks, no Unix permissions, is case-insensitive, and uses large clusters. So don't rely on symlinks, file modes or case-only name differences, and avoid writing one tiny file per asset when a packed file would do. Don't write large outputs to the internal disk. Related: [[game-files-and-archives]].
