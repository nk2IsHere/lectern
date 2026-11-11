//! Pinning Lua's string-hash seed. Lua 5.2.3's `lua_newstate` seeds every
//! new state's string hashes from `time()` and three addresses
//! (`makeseed`), so `pairs` over string keys runs in a new order at every
//! launch and every new state (formats/s2/lua.md "Build"). Scripts that walk a
//! table while another key goes in take different branches from launch to
//! launch (BeaconTown's first pan-camera entry). The port hashes with seed 0.
//! The pin replaces makeseed's result where `lua_newstate` stores it, so
//! each state the exe makes hashes as the port's: `MCSM_HARNESS_LUA_SEED`
//! at launch (wine-oracle-s2.sh defaults it to 0; `off` keeps the clock),
//! `luaseed {value}` later. Every new state emits a `lua_seed` event.

use std::sync::atomic::{AtomicU64, Ordering};

use ilhook::x64::{CallbackOption, HookFlags, HookType, Hooker, Registers};
use serde_json::{json, Value};

use crate::commands::Reply;
use crate::{exe, log};

/// The pinned seed in the low 32 bits; bit 32 set while a pin is on.
static PIN: AtomicU64 = AtomicU64::new(0);
const ON: u64 = 1 << 32;

fn parse(v: &str) -> Option<u64> {
    match v.trim() {
        "off" | "" => Some(0),
        s => s.parse::<u32>().ok().map(|n| ON | n as u64),
    }
}

unsafe extern "win64" fn on_store(regs: *mut Registers, _: usize) {
    // SAFETY: the hook passes the live register block; eax holds makeseed's
    // result and rbx the global_State it is about to be stored in.
    let made = unsafe { (*regs).rax } as u32;
    let pin = PIN.load(Ordering::SeqCst);
    let used = if pin & ON != 0 { pin as u32 } else { made };
    if used != made {
        // SAFETY: as above; ilhook writes the register block back before the
        // moved store runs.
        unsafe { (*regs).rax = used as u64 };
    }
    crate::events::emit(
        json!({"type": "lua_seed", "seed": used, "made": made, "pinned": used != made}),
    );
}

pub fn install() {
    if let Some(p) = std::env::var("MCSM_HARNESS_LUA_SEED")
        .ok()
        .and_then(|s| parse(&s))
    {
        PIN.store(p, Ordering::SeqCst);
        log::line(&format!(
            "Lua string seed pin {p:#x} (MCSM_HARNESS_LUA_SEED)"
        ));
    }
    // SAFETY: the traced store of the seed in lua_newstate (checked bytes),
    // hooked from DllMain before the exe's entry point runs; the 14 moved
    // bytes hold no branch target, and the one RIP-relative lea among them is
    // relocated by ilhook.
    match unsafe {
        Hooker::new(
            exe::a().lua_seed_store,
            HookType::JmpBack(on_store),
            CallbackOption::None,
            0,
            HookFlags::empty(),
        )
        .hook()
    } {
        Ok(h) => {
            std::mem::forget(h);
            log::line(&format!("Lua seed hook at {:#x}", exe::a().lua_seed_store));
        }
        Err(e) => log::line(&format!("Lua seed hook failed: {e:?}")),
    }
}

/// `luaseed {value?}`: pins the string-hash seed of the Lua states made from
/// now on (a number, or "off" for the clock's); answers the pin.
pub fn luaseed(req: &Value, r: Reply) {
    let v = req.get("value").map(|v| match v {
        Value::String(s) => s.clone(),
        v => v.to_string(),
    });
    if let Some(v) = v {
        match parse(&v) {
            Some(p) => PIN.store(p, Ordering::SeqCst),
            None => return r.err(format!("luaseed: not a u32 or \"off\": {v}")),
        }
    }
    let p = PIN.load(Ordering::SeqCst);
    r.ok(json!({"pinned": p & ON != 0, "seed": p as u32}));
}
