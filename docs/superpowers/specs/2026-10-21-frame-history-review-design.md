# Frame history and issue review (player debug tools)

User request, 2026-10-21: "in debug view i'd really like to be able to rewind some frames before current (some issues appear for split second and im not fast enough to catch them) and mark them with issues right in the view, maybe even with a 'drawing/pointing' tool. this will simplify our efforts in reproduction of them."

User decisions: a frame ring for instant scrubbing plus exact replay for full quality (not replay-only, not a full-resolution ring). The coordinator builds it.

## R1. Frame history (always on)

- The player keeps the last **3 s** of shown frames in a GPU ring (`--history=<seconds>`, `0` turns it off). Each entry is one shown frame: the 3D image and every UI scene drawn over it, composited and downscaled to **640×360** (16:9, RGBA8, ~0.9 MB). The ring holds up to 120 entries per second, because the player draws a new frame on every display refresh (120 Hz on the user's ProMotion screen). So 3 s is at most 360 entries, ~330 MB, with textures made as the ring fills (~170 MB at 60 fps). A first version kept 180 entries at 800×450, which covered only ~1.5 s at 120 fps.
- Composited on the GPU right after the frame renders: a blit of the 3D swapchain image (flutter_scene's FullscreenVertex + CopyFragment, linear filtering), then each UI scene's image blended over it in draw order. There is no read-back and no CPU work beyond encoding a few draws, so nothing is added to the UI thread's budget beyond ~0.1 ms.
- Only new frames are kept. A paced or held frame (flutter_scene re-presenting the last image, a RenderDelay hold) and frames while debug-paused or reviewing add nothing, so repeats don't push real frames out.
- Each entry records its game time, game frame number, wall time, and the shown 3D scene.

## R2. Review mode (F7)

- **F7**, or the panel's "Review last frames (F7)", pauses the game (with its audio) and opens the review over the game view. The ring stops recording.
- It shows one ring entry, scaled into the 16:9 viewport, with a bar holding:
  - a scrubber over the entries;
  - the entry's game time and how far before the pause it was (e.g. `t 182.40 s (−0.63 s, frame 10945)`);
  - frame steps: ←/→ one frame, Shift+←/→ ten.
- **Tools** (bar buttons, or keys 1–4): **point** (click: a numbered marker), **arrow** (drag), **pen** (freehand), **box** (drag). Plus a **note** text field. Undo is Cmd/Ctrl+Z, and "clear" empties the current frame's marks.
- Marks belong to the frame they're drawn on, so several frames of one issue can be marked. A small dot on the scrubber shows which frames have marks.
- **Save issue** (button, or Cmd/Ctrl+S) writes the issue (R3), shows the folder, and resumes the game. **Esc** closes without saving and resumes.

## R3. The issue on disk

`dumps/<n>/`, through the existing F12 dump (`state.json` at the pause, `route.jsonl`, the screenshot), plus:
- `issue.json`: the note; the ring's size; and per marked frame its game time, frame, wall time, offset from the pause, and marks. Marks are `{tool, points: [[x, y], …], label}`, with x and y as 0–1 fractions of the 16:9 frame, so they map onto a full-resolution re-render.
- `frame_<frame>.png` (the ring entry) and `frame_<frame>.marked.png` (with the marks drawn) for each marked frame.
- `README`: the existing reproduce line, plus per marked frame:
  - `--route=… --start-at=t:<t−3> --capture=<dir> --at=<t>` re-renders that exact frame at full quality;
  - `--dump-at=<t>` writes the game state of that frame.

The replay is exact on the build and slice that recorded it ([[status-debug-tools]]).

## R4. Tests and checks

- Unit tests:
  - the ring's indexing: wrap-around, the newest-first order, skipping repeats;
  - marks: serialization round trip, normalized coordinates against the viewport;
  - `issue.json` and README content.
- `--review-at=<t>[:save]` opens the review by itself at game time t, for an unattended end-to-end check. With `:save` it places a test mark on the frame 10 back and saves.
- An unattended real-time run must show the review frames correct and the saved files right. Captures stay byte-identical, since the ring only reads the shown images. The per-frame cost of the ring is measured with measure.sh.

## Out of scope

Rewinding the game state itself (that's the exact replay's job). Video export. Marks on the F6 recorder's PNGs.
