//! Pinning the clock seed of `RandomSeed(0)` (S2 design R8). _project.lua
//! calls `RandomSeed(0)` at every boot, and the binding (0x1404c11a0) then
//! seeds the engine's Lua generator (0x1410bcc28, xorshift128: `RandomFloat`,
//! `RandomInt`) and the CRT's `srand` (which S2's `math.random` draws from:
//! stock Lua 5.2's `rand() % RAND_MAX`, 0x14097a2a0 — unlike S1, whose
//! math.random is the engine generator) from `time()` [EXE
//! 0x1404c11cf–0x1404c11fb]. S2 picks visible things with them (the treasure
//! room's banners), so two launches seconds apart draw different frames.
//! The pin replaces the clock in that call: `MCSM_HARNESS_SEED` at launch
//! (wine-oracle-s2.sh defaults it to 1793318400, the port's deterministic
//! seed, mcsm_game `fixedTimeSeed`; 0 = the clock), since the first
//! RandomSeed(0) runs at boot before any client can connect; `seed {value}`
//! changes it later (0 gives the clock back). Explicit `RandomSeed(n)` with
//! n ≠ 0 is left alone.

use std::sync::atomic::{AtomicU32, Ordering};

use ilhook::x64::{CallbackOption, HookFlags, HookType, Hooker, Registers};
use serde_json::{json, Value};

use crate::commands::Reply;
use crate::{exe, log};

/// The Lua generator's state (four u32 words, xorshift128) [EXE 0x1404c11eb].
pub const LUA_RNG: usize = 0x1_410b_cc28;
/// Seed(rng, a, b, c, d) [EXE 0x14032be70].
const SEED_FN: usize = 0x1_4032_be70;
/// The return address of RandomSeed's Seed call [EXE 0x1404c11f4].
const FROM_RANDOM_SEED: u64 = 0x1_404c_11f9;

static PINNED: AtomicU32 = AtomicU32::new(0);
static LAST: AtomicU32 = AtomicU32::new(0);

/// The other clock-seeded generators [EXE]: particle emitters whose seed
/// property is 0 take QueryPerformanceCounter's low dword (0x1405c72ac, the
/// emitter in rbx, seed property at +0x34; 0x1406291de, the object in rdi,
/// seed at +0x3b8), and the audio thread's generator mixes the counter with
/// two global draws (0x14056d0cf). With a pinned seed they get
/// `mix(pinned, n)` instead, n counting such seedings since launch, so
/// particles (and audio randoms) repeat from launch to launch too.
const QPC_SITES: [(u64, &str); 3] = [
    (0x1_405c_72d0, "emitter"),
    (0x1_4062_91fc, "emitter2"),
    (0x1_4056_d121, "audio"),
];

static QPC_SEQ: AtomicU32 = AtomicU32::new(0);

fn mix(a: u32, n: u32) -> u32 {
    // splitmix-style scramble; never 0 (an all-zero xorshift state sticks).
    let mut z = (a as u64) << 32 | n as u64;
    z = (z ^ (z >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
    z ^= z >> 31;
    (z as u32) | 1
}

unsafe extern "win64" fn on_seed(regs: *mut Registers, _: usize) {
    // SAFETY: the hook passes the live register block; at the entry rsp
    // points at the return address.
    let (rng, seed, ret) = unsafe {
        (
            (*regs).rcx as usize,
            (*regs).rdx as u32,
            (*regs).get_stack(0),
        )
    };
    if let Some((_, what)) = QPC_SITES.iter().find(|(r, _)| *r == ret) {
        let pinned = PINNED.load(Ordering::SeqCst);
        if pinned == 0 {
            return;
        }
        // SAFETY: as above; the callers keep the object in rbx / rdi
        // (callee-saved, untouched by the leaf Seed).
        let (rbx, rdi) = unsafe { ((*regs).rbx as usize, (*regs).rdi as usize) };
        let from_clock = match *what {
            "emitter" => exe::read_u32(rbx + 0x34) == Some(0),
            "emitter2" => exe::read_u32(rdi + 0x3b8) == Some(0),
            _ => true,
        };
        if !from_clock {
            return;
        }
        let n = QPC_SEQ.fetch_add(1, Ordering::SeqCst);
        // SAFETY: as above; ilhook writes the register block back on return.
        unsafe {
            (*regs).rdx = mix(pinned, 2 * n) as u64;
            if *what == "audio" {
                (*regs).r8 = mix(pinned, 2 * n + 1) as u64;
            }
        }
        return;
    }
    if rng != LUA_RNG || ret != FROM_RANDOM_SEED {
        return;
    }
    let pinned = PINNED.load(Ordering::SeqCst);
    // RandomSeed(0) passes time(); only that call is replaced. The Lua
    // argument is gone by here, so a seed equal to the clock counts as one.
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0) as u32;
    let from_clock = seed.abs_diff(now) <= 2;
    let used = if pinned != 0 && from_clock {
        pinned
    } else {
        seed
    };
    if used != seed {
        // SAFETY: as above; ilhook writes the register block back on return.
        // rdx is Seed's argument; rbx is RandomSeed's copy of the clock value,
        // which it hands to srand() right after (0x1404c11f9: mov ecx, ebx),
        // and Seed (a leaf) doesn't touch it.
        unsafe {
            (*regs).rdx = used as u64;
            (*regs).rbx = used as u64;
        }
    }
    LAST.store(used, Ordering::SeqCst);
    crate::events::emit(
        json!({"type": "seed", "value": used, "clock": from_clock, "pinned": used != seed}),
    );
    log::line(&format!("RandomSeed: seed {seed} -> {used}"));
}

pub fn install() {
    if let Some(v) = std::env::var("MCSM_HARNESS_SEED")
        .ok()
        .and_then(|s| s.trim().parse::<u32>().ok())
    {
        PINNED.store(v, Ordering::SeqCst);
        log::line(&format!(
            "RandomSeed(0) clock seed pinned to {v} (MCSM_HARNESS_SEED)"
        ));
    }
    // SAFETY: the traced entry of Seed, hooked from DllMain before the exe's
    // entry point runs; its only internal jump targets lie past the moved bytes.
    match unsafe {
        Hooker::new(
            SEED_FN,
            HookType::JmpBack(on_seed),
            CallbackOption::None,
            0,
            HookFlags::empty(),
        )
        .hook()
    } {
        Ok(h) => {
            std::mem::forget(h);
            log::line(&format!("seed hook at {SEED_FN:#x}"));
        }
        Err(e) => log::line(&format!("seed hook failed: {e:?}")),
    }
}

/// `seed {value?}`: pins RandomSeed(0)'s clock seed (0 = the clock again);
/// answers the pinned value, the last seed used and the generator's state.
pub fn seed(req: &Value, r: Reply) {
    if let Some(v) = req.get("value").and_then(Value::as_u64) {
        PINNED.store(v as u32, Ordering::SeqCst);
    }
    let state = exe::read(LUA_RNG, 16).map(|b| {
        b.chunks(4)
            .map(|c| u32::from_le_bytes([c[0], c[1], c[2], c[3]]))
            .collect::<Vec<_>>()
    });
    r.ok(json!({"pinned": PINNED.load(Ordering::SeqCst), "last": LAST.load(Ordering::SeqCst), "state": state, "clock_seeds_replaced": QPC_SEQ.load(Ordering::SeqCst)}));
}

/// Step(rng) 0x14032bf10, the xorshift128 draw every engine generator uses
/// (707 call sites: the Lua generator, the global one at 0x141028928 that
/// nothing seeds, and per-object ones) [EXE].
const STEP_FN: usize = 0x1_4032_bf10;
/// The global engine generator (never seeded: Marsaglia's default state).
pub const ENGINE_RNG: usize = 0x1_4102_8928;

static TRACING: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

type DrawCounts = std::collections::HashMap<(usize, u64), (u64, u32)>;

fn draws() -> std::sync::MutexGuard<'static, DrawCounts> {
    static DRAWS: std::sync::OnceLock<std::sync::Mutex<DrawCounts>> = std::sync::OnceLock::new();
    DRAWS
        .get_or_init(Default::default)
        .lock()
        .unwrap_or_else(|e| e.into_inner())
}

unsafe extern "win64" fn on_step(regs: *mut Registers, _: usize) {
    if !TRACING.load(Ordering::Relaxed) {
        return;
    }
    // SAFETY: the hook passes the live register block; at the entry rsp
    // points at the return address.
    let (rng, ret) = unsafe { ((*regs).rcx as usize, (*regs).get_stack(0)) };
    let frame = exe::frame();
    let mut d = draws();
    let e = d.entry((rng, ret)).or_insert((0, frame));
    e.0 += 1;
}

pub fn install_step() {
    // SAFETY: the traced entry of Step (a leaf with no internal jumps),
    // hooked from DllMain before the exe's entry point runs.
    match unsafe {
        Hooker::new(
            STEP_FN,
            HookType::JmpBack(on_step),
            CallbackOption::None,
            0,
            HookFlags::empty(),
        )
        .hook()
    } {
        Ok(h) => {
            std::mem::forget(h);
            log::line(&format!("rng step hook at {STEP_FN:#x}"));
        }
        Err(e) => log::line(&format!("rng step hook failed: {e:?}")),
    }
}

/// `rng {trace?: bool, clear?: bool}`: counts draws by (generator, caller)
/// while tracing; answers them (generator named "lua", "engine" or its
/// address; first frame seen) and the two global generators' states.
pub fn rng(req: &Value, r: Reply) {
    if req.get("clear").and_then(Value::as_bool).unwrap_or(false) {
        draws().clear();
    }
    if let Some(on) = req.get("trace").and_then(Value::as_bool) {
        TRACING.store(on, Ordering::SeqCst);
    }
    let name = |g: usize| match g {
        LUA_RNG => "lua".to_string(),
        ENGINE_RNG => "engine".to_string(),
        _ => format!("{g:#x}"),
    };
    let mut rows: Vec<Value> = draws()
        .iter()
        .map(|((g, ret), (n, f))| json!({"rng": name(*g), "caller": format!("{ret:#x}"), "draws": n, "first_frame": f}))
        .collect();
    rows.sort_by_key(|v| {
        (
            v["first_frame"].as_u64(),
            v["caller"].as_str().map(str::to_string),
        )
    });
    let state = |a: usize| {
        exe::read(a, 16).map(|b| {
            b.chunks(4)
                .map(|c| u32::from_le_bytes([c[0], c[1], c[2], c[3]]))
                .collect::<Vec<_>>()
        })
    };
    r.ok(json!({"tracing": TRACING.load(Ordering::SeqCst), "lua": state(LUA_RNG), "engine": state(ENGINE_RNG), "draws": rows}))
}
