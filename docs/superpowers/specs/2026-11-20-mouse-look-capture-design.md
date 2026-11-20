# Mouse-look without warps on macOS

Looking around with the mouse in S2 (free walk, stations, peeks) feels as if the mouse resists on macOS.
There ReticleController.lua hides the cursor and re-centres it every frame (`CursorSetAtScreenCenter`), as the exe does with SetCursorPos and GetCursorPos [LOCAL ReticleController.lua], and the player warped the OS pointer back to the centre each frame (CGWarpMouseCursorPosition).
This design takes the warps out of mouse-look on macOS: the pointer is held still and the game reads the mouse's own movement.

## What the owner's run shows

The owner's Ep202 run of 2026-11-20 (about 33,400 warps, all with the cursor hidden), pairing each frame's OS pointer travel between two warps (the warp's answer's place minus the last target) with the game's read (the route's cursor minus the position set), in device pixels (`$MCSM_DATA/evidence/cursor`, `scripts/pairs.py`, `freezes.py`):

- Proved: at about 30 frames a second (380–680 s) the reads match the pointer's travel (path 1.00–1.11 of it, the same net).
  From 2,720 s on, at 100–120 frames a second, the reads' path is 1.2–1.6 times the pointer's while their nets agree: reads overshoot and swing back.
  At 4,401.6 s the pointer moved 184 px and then stood still for 9 frames; the game read 184, 188, then −60, +46, −9, −12, −42 and +23.
- Proved: 202 times the pointer stood still between warps in the middle of a motion (moving in the frames before and after), 863 frames in all, up to 33 frames (0.55 s); pointer events still came in 500 of those frames, and the game read 20,642 px from them.
  The pointer's own place and the events' places disagree around warps, which the timestamp placement of `PointerTravel` cannot settle.
- Proved: in a taller window the centre falls on a half point (564.5); the warped pointer lands at 564.0, and `PointerTravel` shifts the last event half a point for every warp without an event, so the first read after N still frames jumped up N device pixels (up to a quarter of the screen's height after a rest).
- Not a fault: the stretches where the pointer moved hundreds of pixels and the game read nothing (240, 362, 625, 3,868 s) are debug pauses: the game's time stood still for 1,800–2,800 trace lines while the pointer was used elsewhere.
- Inferred: the frozen stretches are macOS's event suppression after a warp (CGWarpMouseCursorPosition suppresses local mouse events for the source's suppression interval; the runner set the interval on a throwaway event source, which the warp never used).

Each warp is a chance for this: at 120 frames a second the pointer is moved by the program 120 times a second, and the hand fights it.

## The design

On macOS, while the game hides the cursor and re-centres it, the player holds the pointer instead of warping it:

- **Hold.** The runner warps the pointer once to the place the game set, dissociates it from the mouse (`CGAssociateMouseAndMouseCursorPosition(0)`) and keeps the OS cursor hidden.
  The pointer stays put; clicks land on the window at that place.
- **Movement.** The runner sums every mouse-move and drag event's `deltaX` and `deltaY` (a local event monitor, `NSEvent`), which keep coming while the pointer is dissociated and carry the system's pointer acceleration, as the pointer's own travel does [INF].
  The sums are points, y down, and only grow (no reset), so a reader takes the difference since its last read.
  The player reads them through the Objective-C runtime (`McsmMouseLook`, `+totalX`, `+totalY`; the run trace notes the sums at each read that moved, and the hold and the let-go), synchronously on the UI isolate (Flutter's merged platform and UI threads on macOS): no message channel, no allocation, no frame waiting for an answer.
- **The game's cursor.** `MouseLook`'s cursor keeps the anchor the game last set, the travel since in whole device pixels (points times the backing scale, the remainder carried to the next read, as the exe's GetCursorPos counts whole pixels of a pointer moving in finer steps), the travel the frame's read took (`sample`), and the anchor's move on CursorSetPos keeping the travel made since the read (`set`), as `PointerTravel` does across a warp.
  The cursor is the anchor plus the travel over the render area's device size, so a screen's width of travel still crosses the screen (`Q-input-s2-reticle-pointer-speed`); the travel stops where the cursor reaches the area's edge, as the pointer stops at the screen's.
  Every pointer event while held reads the sums too, so moves, clicks and wheel steps carry the cursor at that event, and the frame's read takes the rest.
- **When it holds.** After a frame the game stepped, the pointer is held while the cursor is hidden, the frame re-centred it (CursorSetPos), the window has focus (`WindowFocus`), the F1 panel is closed and the F7 review is not open.
  Anything else lets go: the runner re-associates the pointer and puts it where the game's cursor is (the cursor shows again; a frame without a re-centre; the game pauses or its sim stops; the panel opens; the review opens; focus is lost; the view goes away).
  The runner re-associates on its own too when its window resigns key or the app resigns active or quits, so a busy frame never keeps the user's pointer.
- **Unattended and capture runs** never hold or move the pointer: the runner refuses the hold (`Self.unattended`) and the player keeps today's path, whose warps the runner ignores.
- **Records and replays.** The player still posts the cursor it computed (`HostCursorOp`) and a move event per pointer event; the route records what the game read as before, and replays never touch the runner.
- **Elsewhere.** A visible cursor that Lua moves (menus, crafting) keeps today's warp and `PointerTravel`.
  Windows and Linux keep today's path. By reading, their runners answer no warp, so a move event queued before the warp and handled after it counts from the warp's target; Windows coalesces mouse moves and posts one at the new place after SetCursorPos, so this is a risk to check with a mouse there, not a proved fault.

## Not in this design

- Raw (unaccelerated) mouse input: the exe reads the accelerated pointer.
- A reticle speed setting (the quirk's patch idea).

## Plan

1. Runner (`MainFlutterWindow.swift`): `McsmMouseLook` with the local monitor's sums, `holdAtX:y:` (refused unattended or without the key window), `letGoAtX:y:`, the re-associate on resign key, resign active and terminate; `CursorHider` hides while held; the window takes every mouse move.
   The warp's view-to-screen conversion shared with the existing warp.
2. Dart, pure (`platform/mouse_look.dart`): `MouseLookCursor` (sums to whole device pixels, carry, anchor, `sample`, `set`, edge stop) and `MouseLook` (the hold decision, the host calls, letting go once); `holdsPointer` for the conditions.
   Unit tests: carry over reads and backing scales, travel between the read and a set kept, edge stop, hold and let go in each case, a refused hold, no duplicate host calls.
3. Dart, macOS host (`platform/mouse_look_mac.dart`): the class and selectors through `objc.dart`, absent class means no host (an older runner build).
4. Player (`realtime_input.dart`, `realtime_mode.dart`): the decision after each stepped frame before the frame's sets are applied, the held path in the read, the pointer events and CursorSetPos, letting go on the panel, the review, focus and dispose.
5. Docs: `docs/areas/player.md` "Controls" rewritten; the quirk's evidence line if facts change; the owner's attended check list.

## Checks

- `dart test` of the player's platform units; `dart analyze`; the lints from the worktree root.
- Attended, by the owner with a mouse on the Mac: Ep202's free walk, a station, a peek; slow and fast looks, a flick and stop, the reticle onto a dot and a click; the panel, the review, Cmd-Tab and back, a choice showing the cursor; the reticle's speed against the arrow's in a menu.
