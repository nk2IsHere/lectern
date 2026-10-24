//! The host's game pads for the player (docs/formats/engine-api.md "Game
//! pads"). gilrs reads the pads on every desktop platform; this crate picks
//! the one the player uses and hands its state to Dart once a frame, in the
//! standard layout (SDL's controller database maps every known pad onto the
//! Xbox one). What the game does with that state is the engine's poll in
//! Dart (`mcsm_game`'s pad.dart), not here.
//!
//! No `unsafe` here: the state goes back to Dart by value.

use std::sync::Mutex;

use gilrs::{Axis, Button, EventType, GamepadId, Gilrs, GilrsBuilder};

/// One reading: whether a pad is connected, its buttons (the bit order of
/// [`BUTTONS`]), its sticks (−1…1, y up) and triggers (0…1), and its name.
#[repr(C)]
#[derive(Clone, Copy)]
pub struct PadReading {
    /// 1 while a pad is connected; 0 when there is none (the rest is idle).
    pub connected: u8,
    /// 1 for a Microsoft (Xbox) pad, by its USB vendor id.
    pub xbox: u8,
    /// 1 when gilrs could not start (no pad support on this machine).
    pub unavailable: u8,
    pub reserved: u8,
    pub buttons: u32,
    pub left_x: f32,
    pub left_y: f32,
    pub right_x: f32,
    pub right_y: f32,
    pub left_trigger: f32,
    pub right_trigger: f32,
    /// The pad's name, UTF-8, NUL-padded (cut at 63 bytes).
    pub name: [u8; 64],
}

impl PadReading {
    const fn none() -> Self {
        PadReading {
            connected: 0,
            xbox: 0,
            unavailable: 0,
            reserved: 0,
            buttons: 0,
            left_x: 0.0,
            left_y: 0.0,
            right_x: 0.0,
            right_y: 0.0,
            left_trigger: 0.0,
            right_trigger: 0.0,
            name: [0; 64],
        }
    }
}

/// The buttons in [`PadReading::buttons`]' bit order: the face buttons by
/// position (A south, B east, X west, Y north), the shoulders, Back, Start,
/// the stick presses, then the d-pad up, down, left, right. gilrs names the
/// buttons by position for every pad (SDL's controller database), so a
/// PlayStation pad's Cross and a Switch pad's B (both at the bottom) are the
/// game's A, Circle and the Switch A (right) its B, and so on.
pub const BUTTONS: [Button; 14] = [
    Button::South,
    Button::East,
    Button::West,
    Button::North,
    Button::LeftTrigger,
    Button::RightTrigger,
    Button::Select,
    Button::Start,
    Button::LeftThumb,
    Button::RightThumb,
    Button::DPadUp,
    Button::DPadDown,
    Button::DPadLeft,
    Button::DPadRight,
];

/// The Xbox pads' USB vendor (Microsoft).
const MICROSOFT: u16 = 0x045e;

/// gilrs and the pad in use: the last one a button or stick moved on, else
/// the first connected one (the exe reads a single pad).
struct Pads {
    gilrs: Option<Gilrs>,
    active: Option<GamepadId>,
}

static PADS: Mutex<Option<Pads>> = Mutex::new(None);

/// The gilrs setup: raw values, no dead zone or jitter filter of gilrs' own
/// (the engine applies the exe's dead zone to the raw axes), no force
/// feedback (the PC game never rumbles). gilrs' axis-to-button thresholds
/// stay at their defaults: it refuses a pressed value not above the released
/// one (`InvalidAxisToBtn`), and an earlier `set_axis_to_btn(0.5, 0.5)` made
/// every build fail, so no pad was ever read (a DualSense on macOS,
/// 2026-10-24).
fn builder() -> GilrsBuilder {
    GilrsBuilder::new().with_default_filters(false).with_force_feedback(false)
}

/// One connected pad in the list (`mcsm_pad_device`): its SDL GUID (the
/// same for two pads of one model), which of the pads with that GUID it is
/// (in connection order), and its name. `present` 0 past the end.
#[repr(C)]
#[derive(Clone, Copy)]
pub struct PadDevice {
    pub present: u8,
    pub reserved: [u8; 3],
    /// The n-th connected pad with this [`PadDevice::uuid`] (0-based).
    pub nth: u32,
    pub uuid: [u8; 16],
    pub name: [u8; 64],
}

/// Which pad the player plays with.
#[derive(Clone, Copy, PartialEq, Debug)]
enum Choice {
    /// The last one a button or stick moved on, else the first (Auto).
    Any,
    /// The `nth` connected pad with this GUID; none while it isn't there.
    Pad { uuid: [u8; 16], nth: u32 },
}

fn with_pads<T>(f: impl FnOnce(&mut Pads, &mut Gilrs) -> T, unavailable: T) -> T {
    let mut guard = match PADS.lock() {
        Ok(g) => g,
        Err(poisoned) => poisoned.into_inner(),
    };
    let pads = guard.get_or_insert_with(|| Pads {
        gilrs: builder().build().ok(),
        active: None,
    });
    let Some(mut gilrs) = pads.gilrs.take() else {
        return unavailable;
    };
    // Drain the events: they update gilrs' state and the last pad used.
    while let Some(ev) = gilrs.next_event() {
        match ev.event {
            EventType::ButtonPressed(..) => pads.active = Some(ev.id),
            EventType::AxisChanged(_, v, _) if v.abs() > 0.5 => pads.active = Some(ev.id),
            EventType::Disconnected if pads.active == Some(ev.id) => pads.active = None,
            _ => {}
        }
    }
    let r = f(pads, &mut gilrs);
    pads.gilrs = Some(gilrs);
    r
}

/// The connected pads in connection order, with each one's place among the
/// pads of its GUID.
fn connected(gilrs: &Gilrs) -> Vec<(GamepadId, [u8; 16], u32)> {
    let mut out: Vec<(GamepadId, [u8; 16], u32)> = Vec::new();
    for (id, pad) in gilrs.gamepads() {
        let uuid = pad.uuid();
        let nth = out.iter().filter(|(_, u, _)| *u == uuid).count() as u32;
        out.push((id, uuid, nth));
    }
    out
}

fn put_name(dst: &mut [u8; 64], name: &str) {
    let b = name.as_bytes();
    let n = b.len().min(dst.len() - 1);
    dst[..n].copy_from_slice(&b[..n]);
}

/// The `i`-th connected pad (starts gilrs on the first call).
#[no_mangle]
pub extern "C" fn mcsm_pad_device(i: u32) -> PadDevice {
    let none = PadDevice { present: 0, reserved: [0; 3], nth: 0, uuid: [0; 16], name: [0; 64] };
    with_pads(
        |_, gilrs| {
            let list = connected(gilrs);
            let Some(&(id, uuid, nth)) = list.get(i as usize) else { return none };
            let mut d = PadDevice { present: 1, nth, uuid, ..none };
            put_name(&mut d.name, gilrs.gamepad(id).name());
            d
        },
        none,
    )
}

/// The pad in use now (Auto): the last one a button or stick moved on, else
/// the first connected one. Starts gilrs on the first call.
#[no_mangle]
pub extern "C" fn mcsm_pad_read() -> PadReading {
    read(Choice::Any)
}

/// The chosen pad: the `nth` connected pad whose GUID is `uuid_hi` ‖
/// `uuid_lo` (big-endian halves); not connected while it isn't there, and
/// every other pad is ignored.
#[no_mangle]
pub extern "C" fn mcsm_pad_read_chosen(uuid_hi: u64, uuid_lo: u64, nth: u32) -> PadReading {
    let mut uuid = [0u8; 16];
    uuid[..8].copy_from_slice(&uuid_hi.to_be_bytes());
    uuid[8..].copy_from_slice(&uuid_lo.to_be_bytes());
    read(Choice::Pad { uuid, nth })
}

fn read(choice: Choice) -> PadReading {
    let mut unavailable = PadReading::none();
    unavailable.unavailable = 1;
    with_pads(
        |pads, gilrs| {
            let id = match choice {
                Choice::Any => {
                    if pads
                        .active
                        .is_some_and(|id| !gilrs.connected_gamepad(id).is_some_and(|g| g.is_connected()))
                    {
                        pads.active = None;
                    }
                    if pads.active.is_none() {
                        pads.active = gilrs.gamepads().next().map(|(id, _)| id);
                    }
                    pads.active
                }
                Choice::Pad { uuid, nth } => connected(gilrs)
                    .into_iter()
                    .find(|(_, u, n)| *u == uuid && *n == nth)
                    .map(|(id, _, _)| id),
            };
            match id.and_then(|id| gilrs.connected_gamepad(id)) {
                Some(pad) => reading(&pad),
                None => PadReading::none(),
            }
        },
        unavailable,
    )
}

fn reading(pad: &gilrs::Gamepad<'_>) -> PadReading {
    let mut r = PadReading::none();
    r.connected = 1;
    r.xbox = u8::from(pad.vendor_id() == Some(MICROSOFT));
    let axis = |a: Axis| pad.axis_data(a).map_or(0.0, |d| d.value());
    // A d-pad some pads report as a hat (two axes) counts as its buttons.
    let (hat_x, hat_y) = (axis(Axis::DPadX), axis(Axis::DPadY));
    for (i, b) in BUTTONS.iter().enumerate() {
        let hat = match b {
            Button::DPadUp => hat_y > 0.5,
            Button::DPadDown => hat_y < -0.5,
            Button::DPadLeft => hat_x < -0.5,
            Button::DPadRight => hat_x > 0.5,
            _ => false,
        };
        if pad.is_pressed(*b) || hat {
            r.buttons |= 1 << i;
        }
    }
    let trigger = |b: Button| pad.button_data(b).map_or(0.0, |d| d.value());
    r.left_x = axis(Axis::LeftStickX);
    r.left_y = axis(Axis::LeftStickY);
    r.right_x = axis(Axis::RightStickX);
    r.right_y = axis(Axis::RightStickY);
    r.left_trigger = trigger(Button::LeftTrigger2);
    r.right_trigger = trigger(Button::RightTrigger2);
    put_name(&mut r.name, pad.name());
    r
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The real gilrs accepts our setup. Without a pad, or where the machine
    /// has no pad support at all (a container without udev), it may still
    /// fail, but never on its own settings.
    #[test]
    fn the_builder_settings_are_valid() {
        if let Err(e) = builder().build() {
            assert!(
                !matches!(e, gilrs::Error::InvalidAxisToBtn),
                "gilrs rejects our settings: {e}"
            );
        }
    }

    /// gilrs' SDL names → its buttons (gilrs 0.11 src/mapping/mod.rs).
    fn sdl_button(name: &str) -> Option<Button> {
        Some(match name {
            "a" => Button::South,
            "b" => Button::East,
            "x" => Button::West,
            "y" => Button::North,
            "leftshoulder" => Button::LeftTrigger,
            "rightshoulder" => Button::RightTrigger,
            "back" => Button::Select,
            "start" => Button::Start,
            "leftstick" => Button::LeftThumb,
            "rightstick" => Button::RightThumb,
            _ => return None,
        })
    }

    /// The game's button for raw HID button `raw` under an SDL mapping line:
    /// its gilrs button, then its bit in [`BUTTONS`] by the game's names.
    fn game_button(mapping: &str, raw: u32) -> Option<&'static str> {
        const NAMES: [&str; 10] = ["A", "B", "X", "Y", "LB", "RB", "Back", "Start", "L3", "R3"];
        let b = mapping.split(',').find_map(|f| {
            let (k, v) = f.split_once(':')?;
            (v == format!("b{raw}")).then(|| sdl_button(k)).flatten()
        })?;
        BUTTONS.iter().position(|x| *x == b).and_then(|i| NAMES.get(i).copied())
    }

    // macOS lines of gilrs 0.11.2's bundled SDL_GameControllerDB.
    const XBOX_SERIES: &str = "030000005e040000130b000001050000,Xbox Series Controller,a:b0,b:b1,back:b10,dpdown:h0.4,dpleft:h0.8,dpright:h0.2,dpup:h0.1,guide:b12,leftshoulder:b6,leftstick:b13,lefttrigger:a5,leftx:a0,lefty:a1,rightshoulder:b7,rightstick:b14,righttrigger:a4,rightx:a2,righty:a3,start:b11,x:b3,y:b4,platform:Mac OS X,";
    const DUALSENSE: &str = "030000004c050000e60c000000010000,PS5 Controller,a:b1,b:b2,back:b8,dpdown:h0.4,dpleft:h0.8,dpright:h0.2,dpup:h0.1,guide:b12,leftshoulder:b4,leftstick:b10,lefttrigger:a3,leftx:a0,lefty:a1,misc1:b14,rightshoulder:b5,rightstick:b11,righttrigger:a4,rightx:a2,righty:a5,start:b9,touchpad:b13,x:b0,y:b3,platform:Mac OS X,";
    const SWITCH_PRO: &str = "030000007e0500000920000000000000,Nintendo Switch Pro Controller,a:b0,b:b1,back:b8,dpdown:h0.4,dpleft:h0.8,dpright:h0.2,dpup:h0.1,guide:b12,leftshoulder:b4,leftstick:b10,lefttrigger:b6,leftx:a0,lefty:a1,rightshoulder:b5,rightstick:b11,righttrigger:b7,rightx:a2,righty:a3,start:b9,x:b2,y:b3,platform:Mac OS X,";

    #[test]
    fn xbox_buttons_are_themselves() {
        // HID order: A, B, (c), X, Y, (z), LB, RB, …, View 10, Menu 11, sticks 13/14.
        for (raw, game) in [(0, "A"), (1, "B"), (3, "X"), (4, "Y"), (6, "LB"), (7, "RB"), (10, "Back"), (11, "Start"), (13, "L3"), (14, "R3")] {
            assert_eq!(game_button(XBOX_SERIES, raw), Some(game), "raw b{raw}");
        }
    }

    #[test]
    fn dualsense_maps_by_position() {
        // HID order: Square 0, Cross 1, Circle 2, Triangle 3, L1 4, R1 5,
        // Create 8, Options 9, L3 10, R3 11.
        for (raw, label, game) in [
            (1, "Cross (bottom)", "A"),
            (2, "Circle (right)", "B"),
            (0, "Square (left)", "X"),
            (3, "Triangle (top)", "Y"),
            (4, "L1", "LB"),
            (5, "R1", "RB"),
            (8, "Create", "Back"),
            (9, "Options", "Start"),
            (10, "L3", "L3"),
            (11, "R3", "R3"),
        ] {
            assert_eq!(game_button(DUALSENSE, raw), Some(game), "{label}");
        }
    }

    #[test]
    fn switch_pro_maps_by_position() {
        // HID order: B 0 (bottom), A 1 (right), Y 2 (left), X 3 (top), L 4,
        // R 5, ZL 6, ZR 7, − 8, + 9: the labels are swapped against Xbox,
        // the positions are not.
        for (raw, label, game) in [
            (0, "B (bottom)", "A"),
            (1, "A (right)", "B"),
            (2, "Y (left)", "X"),
            (3, "X (top)", "Y"),
            (4, "L", "LB"),
            (5, "R", "RB"),
            (8, "Minus", "Back"),
            (9, "Plus", "Start"),
        ] {
            assert_eq!(game_button(SWITCH_PRO, raw), Some(game), "{label}");
        }
        // ZL/ZR are the triggers (read as values, not in the bits).
        assert_eq!(game_button(SWITCH_PRO, 6), None);
    }

    #[test]
    fn reading_is_c_sized() {
        assert_eq!(std::mem::size_of::<PadReading>(), 4 + 4 + 6 * 4 + 64);
    }

    #[test]
    fn device_is_c_sized() {
        assert_eq!(std::mem::size_of::<PadDevice>(), 4 + 4 + 16 + 64);
    }

    #[test]
    fn no_chosen_pad_reads_as_none() {
        let r = mcsm_pad_read_chosen(0x0123_4567_89ab_cdef, 0xfedc_ba98_7654_3210, 7);
        assert_eq!(r.connected, 0);
        assert_eq!(r.buttons, 0);
        // The list ends with a non-present entry.
        assert_eq!(mcsm_pad_device(1000).present, 0);
    }

    #[test]
    fn reads_without_a_pad() {
        // No pad attached on a build machine: not connected, nothing held.
        let r = mcsm_pad_read();
        if r.connected == 0 {
            assert_eq!(r.buttons, 0);
        }
    }
}
