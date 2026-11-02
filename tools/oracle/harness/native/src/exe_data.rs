//! The per-exe data files (`tools/oracle/harness/exes/*.json`, embedded at
//! build time): the hook, call and memory addresses of one exe build and the
//! bytes expected at its hook sites. The loaded module's PE header (image
//! base, TimeDateStamp, SizeOfImage) picks the file; with none matching the
//! harness hooks nothing. The facts behind the values are in docs/formats.

use std::collections::HashMap;

use serde_json::Value;

/// One data file's values.
pub struct ExeData {
    pub id: String,
    addresses: HashMap<String, u64>,
    bytes: HashMap<String, Vec<u8>>,
}

impl ExeData {
    /// The address named `name`; an error names the file and the key.
    pub fn addr(&self, name: &str) -> Result<usize, String> {
        let a = self
            .addresses
            .get(name)
            .ok_or_else(|| format!("{}: no address {name:?}", self.id))?;
        usize::try_from(*a).map_err(|_| format!("{}: {name} {a:#x} doesn't fit", self.id))
    }

    /// The bytes expected at the hook site `name`.
    pub fn bytes(&self, name: &str) -> Result<&[u8], String> {
        self.bytes
            .get(name)
            .map(Vec::as_slice)
            .ok_or_else(|| format!("{}: no bytes {name:?}", self.id))
    }
}

/// The loaded exe's identity, read from its own PE header in memory.
pub struct Identity {
    pub base: usize,
    pub timestamp: u32,
    pub image_size: u32,
}

impl std::fmt::Display for Identity {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(
            f,
            "base {:#x}, TimeDateStamp {:#x}, SizeOfImage {:#x}",
            self.base, self.timestamp, self.image_size
        )
    }
}

/// Reads the identity of the module at `base` through `read` (a fault-free
/// memory read): the NT header at e_lfanew, its TimeDateStamp (+8) and the
/// optional header's SizeOfImage (+24 +56, the same offset in PE32 and PE32+).
pub fn identify(
    base: usize,
    read: impl Fn(usize, usize) -> Option<Vec<u8>>,
) -> Result<Identity, String> {
    let u32_at = |a: usize| read(a, 4).map(|b| u32::from_le_bytes([b[0], b[1], b[2], b[3]]));
    let nt = base + u32_at(base + 0x3c).ok_or("PE header unreadable")? as usize;
    if read(nt, 4).as_deref() != Some(b"PE\0\0") {
        return Err(format!("no PE signature at {nt:#x}"));
    }
    Ok(Identity {
        base,
        timestamp: u32_at(nt + 8).ok_or("TimeDateStamp unreadable")?,
        image_size: u32_at(nt + 24 + 56).ok_or("SizeOfImage unreadable")?,
    })
}

fn hex(v: &Value) -> Option<u64> {
    let s = v.as_str()?;
    u64::from_str_radix(s.strip_prefix("0x")?, 16).ok()
}

/// A data file as written: the exe's name, its identity (the base as u64,
/// so a 64-bit exe's file parses in the 32-bit harness too) and its values.
struct File {
    exe: String,
    base: u64,
    timestamp: u64,
    image_size: u64,
    data: ExeData,
}

/// Parses one data file (`id` names it in errors).
fn parse(id: &str, text: &str) -> Result<File, String> {
    let v: Value = serde_json::from_str(text).map_err(|e| format!("{id}: {e}"))?;
    let field = |k: &str| hex(&v[k]).ok_or_else(|| format!("{id}: {k} missing or not 0x hex"));
    let exe = v["exe"]
        .as_str()
        .ok_or(format!("{id}: no exe"))?
        .to_string();
    let (base, timestamp, image_size) = (field("base")?, field("timestamp")?, field("image_size")?);
    let mut addresses = HashMap::new();
    for (k, a) in v["addresses"]
        .as_object()
        .ok_or(format!("{id}: no addresses"))?
    {
        addresses.insert(
            k.clone(),
            hex(a).ok_or(format!("{id}: address {k} not 0x hex"))?,
        );
    }
    let mut bytes = HashMap::new();
    for (k, b) in v["bytes"].as_object().ok_or(format!("{id}: no bytes"))? {
        let list: Result<Vec<u8>, _> = b
            .as_str()
            .unwrap_or("")
            .split_whitespace()
            .map(|x| u8::from_str_radix(x, 16))
            .collect();
        bytes.insert(
            k.clone(),
            list.map_err(|e| format!("{id}: bytes {k}: {e}"))?,
        );
    }
    let data = ExeData {
        id: id.to_string(),
        addresses,
        bytes,
    };
    Ok(File {
        exe,
        base,
        timestamp,
        image_size,
        data,
    })
}

/// The embedded file for `exe` whose identity is `found`'s, or an error that
/// names the identity, so a new exe build is easy to add.
pub fn select(files: &[(&str, &str)], found: &Identity, exe: &str) -> Result<ExeData, String> {
    for (id, text) in files {
        let f = parse(id, text)?;
        if !f.exe.eq_ignore_ascii_case(exe)
            || f.timestamp != found.timestamp as u64
            || f.image_size != found.image_size as u64
        {
            continue;
        }
        if f.base != found.base as u64 {
            return Err(format!(
                "{exe} ({id}) loaded at {:#x}, not {:#x} (ASLR not cleared?)",
                found.base, f.base
            ));
        }
        return Ok(f.data);
    }
    Err(format!(
        "no exe data file for this {exe} ({found}): the harness hooks nothing; \
         add tools/oracle/harness/exes/<name>-<timestamp>-<image size>.json for it"
    ))
}

/// Checks that each named hook site holds its expected bytes.
pub fn check_sites(
    data: &ExeData,
    sites: &[&str],
    read: impl Fn(usize, usize) -> Option<Vec<u8>>,
) -> Result<(), String> {
    for site in sites {
        let want = data.bytes(site)?;
        let at = data.addr(site)?;
        let got = read(at, want.len()).ok_or(format!("{site} unreadable"))?;
        if got != want {
            return Err(format!("unexpected bytes at {site}: {got:02x?}"));
        }
    }
    Ok(())
}
