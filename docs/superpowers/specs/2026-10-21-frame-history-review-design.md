# Frame history and issue review (player debug tools)

Status: decided and built 2026-10-21; in use.

## Decision

Play-testers need to catch artefacts that last a split second and mark them in the view, so a fix can reproduce them.
Decided 2026-10-21: a GPU ring of recently shown frames for instant scrubbing, plus the exact route replay for full-quality re-renders of a marked frame.
- Rejected: replay only (too slow to find the frame); a full-resolution ring (memory).

## Current design

**The ring** (`apps/mcsm_player/lib/src/app/debug/frame_history.dart`):
- Always on; keeps the last 3 s of shown frames (`--history=<s>`, `0` turns it off).
- Up to 120 entries a second, because the player draws a new frame on every display refresh.
- Each entry is the 3D image with every UI scene blended over it, downscaled to 640×360 RGBA8 (~0.9 MB), composited on the GPU right after the render; nothing is read back while playing.
- Textures are made as the ring fills (~330 MB at most).
- Only new frames go in: repeats (paced or held frames), paused frames and frames during the review are skipped.
- Each entry records game time, game frame, wall time and the shown 3D scene.
- Cost: paint.overlay +0.02–0.03 ms.

**The review** (F7, or the panel's "Review last frames (F7)"; `review_view.dart`):
- Pauses the game and its audio, stops the ring, shows one entry in the 16:9 viewport.
- Scrub with the strip, ←/→ one frame, Shift ten.
- Mark with point, arrow, pen or box (keys 1–4), add a note, undo with Cmd/Ctrl+Z; marks belong to the frame they're drawn on.
- While it is open, keys and clicks don't reach the game.
- Save (Cmd/Ctrl+S) writes the issue and resumes; Esc closes without saving.

**The issue on disk** (`issue.dart`), inside the usual F12 dump `dumps/<n>/`:
- `issue.json`: the note and, per marked frame, game time, frame, wall time, offset from the pause and marks (`{tool, points, label}`, points as 0–1 fractions of the 16:9 frame).
- `frame_<n>.png` and `frame_<n>.marked.png` per marked frame.
- README lines that re-render each marked frame at full quality (`--route=… --start-at=t:… --capture=<dir> --at=<t>`) and write its state (`--dump-at=<t>`) by exact replay on the same build and slice.

**Checks:** `--review-at=<t>[:save]` opens the review unattended (`:save` marks the frame 10 back and saves); unit tests cover the ring's indexing, marks and the issue files; captures stay byte-identical (the ring only reads shown images).

The later `--catch=on` mode reads back the ring's frames and the window's own surface to flag one-frame glitches that happen only in compositing.

Out of scope: rewinding game state (the replay does that), video export.

## Links

- docs/areas/player.md (debug tools, F1 panel, F7, `--catch`)
- docs/areas/testing.md (routes and exact replay)
