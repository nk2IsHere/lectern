---
name: status-pad
description: Controller support (fix-pad, 2026-10-24) — the exe's pad poll ported (events, dead zone, double-A, hat, trigger axis), the joystick Lua bindings, pad mode through S1's own scripts; host pads read through gilrs (packages/mcsm_pad, Rust) by button position; routes record the pad; harness `pad` drives the real exe
type: project
---

User, 2026-10-23: "and controller support"; 2026-10-24: port only how the game interacts with a pad, read devices with a library (gilrs confirmed); accept every pad gilrs supports (Xbox, PlayStation, Switch, generic) mapped by position; no exe hacks in the port.

- **Engine (mcsm_game pad.dart, api/rest.dart):** the exe's poll 0x576370 at the start of the input dispatch over a `PadState` (the DirectInput view of an Xbox pad): buttons as platform codes through the remap, A twice within 0.35 s → 0x304 instead, the hat as four d-pad buttons, sticks 0x400/0x401 with the per-axis dead zone 9000/32767, both triggers on 0x402, the virtual cursor when the joystick is disabled. Bindings: InputHasJoystick, InputSupportsJoystick, IsJoystickXbox, InputEnableJoystick, InputIsJoystickEnabled, InputSetCursorLimits; InputSetJoystickDeadzone and InputSetVibration are no-ops as on PC (no rumble); InputPlatformSupportsEvent by the exe's rule. Facts: docs/formats/engine-api.md "Game pads".
- **Host:** `packages/mcsm_pad` (gilrs 0.11 without its filters, rust-version 1.88, no unsafe) returns the pad in use by value each frame; the player (`--pad=on|off`, off for unattended `--background=on` runs) turns it into a `PadState` (`PadFeed`, input_map.dart) and posts a `PadOp` on change. Every pad counts as an Xbox pad (`IsJoystickXbox` true): the PC game ships only Xbox art; PlayStation/Switch glyphs are a mod (docs/mods/README.md). Linux builds need `libudev-dev`.
- **Routes:** each frame records `pad` once a pad exists, replay restores it; input scripts take `"pad": "a"`, `["a", s]`, `["stick", x, y, s]`; `Autopilot(pad: true)` plays struggles/QTEs on the pad. Without a pad nothing changes (no `pad` key, no poll).
- **Oracle:** harness `pad` (stand-in DirectInput device in the VM's exe only) — the exe's events matched the port's values exactly (engine-api.md); treehouse choice taken with A in both.
- **Open:** a physical-pad check on the user's Mac/Windows/Linux (device reading is untested on hardware here).

**How to apply:** pad behaviour belongs to the Lua and the poll; never decide pad UI in the player. New pad facts go into engine-api.md "Game pads".
