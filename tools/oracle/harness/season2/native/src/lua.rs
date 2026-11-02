//! Lua on the game's main state (S2 design R3). The helper library is S1's
//! harness.lua (tools/oracle/harness/native/src) with S2's overlay
//! harness_s2.lua on top (S2's debug menu, dialog UI and project switch); both
//! are loaded into each new state (the engine makes a new one on every reset)
//! and kept in the registry under "mcsm.harness"; they turn results into JSON.

use std::ffi::{c_char, CString};

use serde_json::Value;

use crate::exe::{self, LuaState, LUA_REGISTRYINDEX, LUA_TFUNCTION, LUA_TSTRING, LUA_TTABLE};

const HARNESS_LUA: &str = include_str!("../../../native/src/harness.lua");
const OVERLAY_LUA: &str = include_str!("harness_s2.lua");
const KEY: &[u8] = b"mcsm.harness\0";

fn state() -> Result<LuaState, String> {
    let l = exe::read_u64(exe::a().main_state).unwrap_or(0) as usize;
    if l == 0 {
        return Err("no Lua state yet".into());
    }
    Ok(l as LuaState)
}

/// The string at `idx` (or a description of the value).
///
/// # Safety
/// Main thread, live state, valid index.
unsafe fn string_at(l: LuaState, idx: i32) -> String {
    // SAFETY: caller's contract.
    unsafe {
        if exe::lua_type(l, idx) != LUA_TSTRING {
            return format!("(a value of Lua type {})", exe::lua_type(l, idx));
        }
        let mut len = 0usize;
        let p = exe::lua_tolstring(l, idx, &mut len);
        if p.is_null() {
            return String::new();
        }
        String::from_utf8_lossy(std::slice::from_raw_parts(p as *const u8, len)).into_owned()
    }
}

/// Pushes the helper table, loading it into this state the first time.
///
/// # Safety
/// Main thread, live state.
unsafe fn push_helper(l: LuaState) -> Result<(), String> {
    // SAFETY: caller's contract; plain stack operations on the registry.
    unsafe {
        exe::lua_getfield(l, LUA_REGISTRYINDEX, KEY.as_ptr() as *const c_char);
        if exe::lua_type(l, -1) == LUA_TTABLE {
            return Ok(());
        }
        exe::lua_settop(l, -2);
        let name = b"=mcsm.harness\0";
        let mode = b"t\0";
        if exe::lual_loadbufferx(
            l,
            HARNESS_LUA.as_ptr() as *const c_char,
            HARNESS_LUA.len(),
            name.as_ptr() as *const c_char,
            mode.as_ptr() as *const c_char,
        ) != 0
        {
            let e = string_at(l, -1);
            exe::lua_settop(l, -2);
            return Err(format!("harness.lua: {e}"));
        }
        if exe::lua_pcallk(l, 0, 1, 0, 0, std::ptr::null()) != 0 {
            let e = string_at(l, -1);
            exe::lua_settop(l, -2);
            return Err(format!("harness.lua: {e}"));
        }
        if exe::lua_type(l, -1) != LUA_TTABLE {
            exe::lua_settop(l, -2);
            return Err("harness.lua did not return a table".into());
        }
        // The S2 overlay is called with H and returns it.
        let name = b"=mcsm.harness_s2\0";
        if exe::lual_loadbufferx(
            l,
            OVERLAY_LUA.as_ptr() as *const c_char,
            OVERLAY_LUA.len(),
            name.as_ptr() as *const c_char,
            mode.as_ptr() as *const c_char,
        ) != 0
        {
            let e = string_at(l, -1);
            exe::lua_settop(l, -3);
            return Err(format!("harness_s2.lua: {e}"));
        }
        // stack: H, overlay -> overlay, H
        exe::lua_insert(l, -2);
        if exe::lua_pcallk(l, 1, 1, 0, 0, std::ptr::null()) != 0 {
            let e = string_at(l, -1);
            exe::lua_settop(l, -2);
            return Err(format!("harness_s2.lua: {e}"));
        }
        if exe::lua_type(l, -1) != LUA_TTABLE {
            exe::lua_settop(l, -2);
            return Err("harness_s2.lua did not return a table".into());
        }
        // registry["mcsm.harness"] = H (setfield pops it), then push it again.
        exe::lua_setfield(l, LUA_REGISTRYINDEX, KEY.as_ptr() as *const c_char);
        exe::lua_getfield(l, LUA_REGISTRYINDEX, KEY.as_ptr() as *const c_char);
        Ok(())
    }
}

/// Calls `H[name](args…)` where the arguments are pushed by `push`; the helper
/// answers with one JSON string, which is parsed here.
fn call(name: &str, push: impl FnOnce(LuaState) -> Result<i32, String>) -> Result<Value, String> {
    let l = state()?;
    let cname = CString::new(name).map_err(|e| e.to_string())?;
    // SAFETY: main thread (On::Main / the pump hook), live main state between
    // frames; the stack is restored to `top` on every path.
    unsafe {
        let top = exe::lua_gettop(l);
        let r = (|| {
            push_helper(l)?;
            exe::lua_getfield(l, -1, cname.as_ptr());
            if exe::lua_type(l, -1) != LUA_TFUNCTION {
                return Err(format!("harness.lua has no function {name:?}"));
            }
            let nargs = push(l)?;
            if exe::lua_pcallk(l, nargs, 1, 0, 0, std::ptr::null()) != 0 {
                return Err(string_at(l, -1));
            }
            Ok(string_at(l, -1))
        })();
        exe::lua_settop(l, top);
        let text = r?;
        let v: Value = serde_json::from_str(&text)
            .map_err(|e| format!("bad JSON from harness.lua ({e}): {text}"))?;
        if v.get("ok").and_then(Value::as_bool) == Some(true) {
            Ok(v.get("result").cloned().unwrap_or(Value::Null))
        } else {
            Err(v
                .get("error")
                .and_then(Value::as_str)
                .unwrap_or("error")
                .to_string())
        }
    }
}

fn push_str(l: LuaState, s: &str) {
    // SAFETY: main thread, live state; pushlstring copies the bytes.
    unsafe {
        exe::lua_pushlstring(l, s.as_ptr() as *const c_char, s.len());
    }
}

/// Runs a chunk of Lua text on the main state; the result is the list of its
/// returned values (H.run: compiled by `load`, called with pcall/traceback).
pub fn eval(code: &str) -> Result<Value, String> {
    call("run", |l| {
        push_str(l, code);
        Ok(1)
    })
}

/// Evaluates `return (<expr>)`: Some(value) when truthy.
pub fn truthy(expr: &str) -> Result<Option<Value>, String> {
    let v = call("truthy", |l| {
        push_str(l, expr);
        Ok(1)
    })?;
    Ok(if v.is_null() || v == Value::Bool(false) {
        None
    } else {
        Some(v)
    })
}

/// Calls H.<name> with JSON arguments (passed to Lua as one JSON text that
/// harness.lua decodes).
pub fn call_h(name: &str, args: &[Value]) -> Result<Value, String> {
    let text = Value::Array(args.to_vec()).to_string();
    call("call", |l| {
        push_str(l, name);
        push_str(l, &text);
        Ok(2)
    })
}
