//! The `.enl` file (formats/s2/enlighten.md "Layers"): an MSV6 meta stream
//! whose root `EnlightenData` holds the systems' and probe sets' Enlighten
//! 3.05 objects, each one length-prefixed blob = the object's struct image
//! and its data blocks. The loader keeps every blob as shipped, 16-byte
//! aligned in memory as the exe's allocations are, and finds each data block
//! where the exe's loader points the stale pointers ("Pointer fixing at
//! load"), so an object the exe would reject fails here too.

mod objects;

pub use objects::{ClusterAlbedo, InputWorkspace, RadProbeSetCore, RadSystemCore, Visibility};

use std::fmt;

/// A load error: what failed, as the reader names it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EnlError(pub String);

impl fmt::Display for EnlError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.0)
    }
}

impl std::error::Error for EnlError {}

pub type Result<T> = std::result::Result<T, EnlError>;

fn check(cond: bool, msg: impl FnOnce() -> String) -> Result<()> {
    if cond {
        Ok(())
    } else {
        Err(EnlError(msg()))
    }
}

pub fn u16_at(d: &[u8], o: usize) -> u16 {
    u16::from_le_bytes([d[o], d[o + 1]])
}

pub fn u32_at(d: &[u8], o: usize) -> u32 {
    u32::from_le_bytes([d[o], d[o + 1], d[o + 2], d[o + 3]])
}

pub fn i32_at(d: &[u8], o: usize) -> i32 {
    u32_at(d, o) as i32
}

pub fn u64_at(d: &[u8], o: usize) -> u64 {
    u64::from_le_bytes(d[o..o + 8].try_into().unwrap())
}

pub fn f32_at(d: &[u8], o: usize) -> f32 {
    f32::from_bits(u32_at(d, o))
}

const fn align16(x: usize) -> usize {
    (x + 15) & !15
}

/// Bytes held 16-byte aligned (the exe's blobs and data blocks are).
pub struct Aligned {
    words: Vec<u128>,
    len: usize,
}

impl Aligned {
    pub fn new(bytes: &[u8]) -> Self {
        let mut words = vec![0u128; bytes.len().div_ceil(16)];
        for (w, c) in words.iter_mut().zip(bytes.chunks(16)) {
            let mut b = [0u8; 16];
            b[..c.len()].copy_from_slice(c);
            *w = u128::from_le_bytes(b);
        }
        Aligned {
            words,
            len: bytes.len(),
        }
    }

    pub fn bytes(&self) -> &[u8] {
        // Safe view of the words as bytes: u128 has no padding and any
        // byte pattern is valid; only the first `len` bytes are exposed.
        let full: &[u8] = bytemuck_bytes(&self.words);
        &full[..self.len]
    }

    pub fn len(&self) -> usize {
        self.len
    }

    pub fn is_empty(&self) -> bool {
        self.len == 0
    }
}

fn bytemuck_bytes(w: &[u128]) -> &[u8] {
    // SAFETY: u128 is plain old data without padding; the returned slice
    // covers exactly the same memory and lives as long as `w`.
    unsafe { std::slice::from_raw_parts(w.as_ptr() as *const u8, std::mem::size_of_val(w)) }
}

/// One data block record (`RadDataBlock`: u64 pointer, u32 length, u16 type,
/// u16 flag) with the offset of its data inside the blob.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Block {
    /// Offset of the record in the struct image.
    pub rec: usize,
    /// The stale 64-bit pointer from the precompute machine.
    pub stale_ptr: u64,
    pub len: usize,
    pub ty: u16,
    pub flag: u16,
    /// Offset of the block's data in the blob (None when empty).
    pub data: Option<usize>,
}

/// An Enlighten object: its blob and its blocks.
pub struct Object {
    pub blob: Aligned,
    pub blocks: Vec<Block>,
}

impl Object {
    fn new(bytes: &[u8], header: usize, recs: &[usize], name: &str) -> Result<Object> {
        check(bytes.len() >= header, || {
            format!("{name}: blob shorter than header")
        })?;
        let mut pos = header;
        let mut blocks = Vec::with_capacity(recs.len());
        for &o in recs {
            let stale_ptr = u64_at(bytes, o);
            let len = u32_at(bytes, o + 8) as usize;
            let ty = u16_at(bytes, o + 12);
            let flag = u16_at(bytes, o + 14);
            let data = if len > 0 {
                pos = align16(pos);
                check(pos + len <= bytes.len(), || {
                    format!("{name}: block at +0x{o:x} overruns blob")
                })?;
                let p = pos;
                pos += len;
                Some(p)
            } else {
                None
            };
            blocks.push(Block {
                rec: o,
                stale_ptr,
                len,
                ty,
                flag,
                data,
            });
        }
        check(pos == bytes.len() || align16(pos) == bytes.len(), || {
            format!(
                "{name}: blob length {} != header + blocks {}",
                bytes.len(),
                pos
            )
        })?;
        Ok(Object {
            blob: Aligned::new(bytes),
            blocks,
        })
    }

    pub fn bytes(&self) -> &[u8] {
        self.blob.bytes()
    }

    /// The data of block `i` (empty when the block is empty).
    pub fn block(&self, i: usize) -> &[u8] {
        let b = &self.blocks[i];
        match b.data {
            Some(p) => &self.bytes()[p..p + b.len],
            None => &[],
        }
    }

    pub fn guid(&self) -> (u64, u64) {
        guid_at(self.bytes(), 0)
    }
}

fn guid_at(d: &[u8], o: usize) -> (u64, u64) {
    (u64_at(d, o), u64_at(d, o + 8))
}

/// `EnlightenSystemData`: name Symbol, env tile Symbol and four objects.
pub struct SystemData {
    pub name: u64,
    pub env: u64,
    pub core: RadSystemCore,
    pub iw: InputWorkspace,
    pub cawm: ClusterAlbedo,
    pub vis: Visibility,
    pub blob_sizes: [usize; 4],
}

impl SystemData {
    pub fn guid(&self) -> (u64, u64) {
        self.core.obj.guid()
    }

    /// System `i` from its four blobs (RadSystemCore, InputWorkspace,
    /// ClusterAlbedo, PrecomputedVisibility), as the `.enl` file or the
    /// slice holds them; the checks are the loader's.
    pub fn from_blobs(i: usize, name: u64, env: u64, bl: [&[u8]; 4]) -> Result<SystemData> {
        let s = SystemData {
            name,
            env,
            core: RadSystemCore::parse(bl[0])?,
            iw: InputWorkspace::parse(bl[1])?,
            cawm: ClusterAlbedo::parse(bl[2])?,
            vis: Visibility::parse(bl[3])?,
            blob_sizes: [bl[0].len(), bl[1].len(), bl[2].len(), bl[3].len()],
        };
        let g = s.guid();
        check(s.iw.obj.guid() == g, || {
            format!("system {i}: iw GUID differs from RadSystemCore")
        })?;
        check(s.cawm.obj.guid() == g, || {
            format!("system {i}: cawm GUID differs from RadSystemCore")
        })?;
        check(s.vis.guid() == g, || {
            format!("system {i}: vis GUID differs from RadSystemCore")
        })?;
        check(s.cawm.clusters() == s.iw.clusters(), || {
            format!("system {i}: CAWM clusters != IW clusters")
        })?;
        if !s.core.gerd().is_empty() {
            check(u32_at(s.core.gerd(), 8) as usize == s.iw.clusters(), || {
                format!("system {i}: GERD clusters != IW")
            })?;
        }
        Ok(s)
    }
}

/// `EnlightenProbeData`.
pub struct ProbeData {
    pub env: u64,
    pub core: RadProbeSetCore,
    pub size: usize,
}

impl ProbeData {
    pub fn from_blob(env: u64, b: &[u8]) -> Result<ProbeData> {
        Ok(ProbeData {
            env,
            core: RadProbeSetCore::parse(b)?,
            size: b.len(),
        })
    }
}

/// `EnlightenData`: the whole file.
pub struct EnlightenData {
    pub signature: (u64, u32, u32),
    pub name: String,
    /// (class CRC, version CRC) of the MSV6 class table.
    pub classes: Vec<(u64, u32)>,
    pub systems: Vec<SystemData>,
    pub probes: Vec<ProbeData>,
}

/// CRC-64/ECMA-182 of the lowercased string (Telltale Symbol / type CRC).
pub fn crc64(s: &str) -> u64 {
    const P: u64 = 0x42F0_E1EB_A9EA_3693;
    let mut c: u64 = 0;
    for b in s.to_ascii_lowercase().bytes() {
        c ^= (b as u64) << 56;
        for _ in 0..8 {
            c = if c >> 63 != 0 { (c << 1) ^ P } else { c << 1 };
        }
    }
    c
}

impl EnlightenData {
    pub fn parse(d: &[u8]) -> Result<Self> {
        check(d.len() >= 20 && &d[..4] == b"6VSM", || {
            "not an MSV6 stream".into()
        })?;
        let dsz = u32_at(d, 4) as usize;
        let (dbg, asy, n) = (u32_at(d, 8), u32_at(d, 12), u32_at(d, 16) as usize);
        check(dbg == 0 && asy == 0 && dsz & 0x8000_0000 == 0, || {
            "unexpected sections/compression".into()
        })?;
        let classes: Vec<(u64, u32)> = (0..n)
            .map(|i| (u64_at(d, 20 + 12 * i), u32_at(d, 28 + 12 * i)))
            .collect();
        let mut o = 20 + 12 * n;
        check(o + dsz == d.len(), || "MSV6 size mismatch".into())?;
        check(
            classes.first().map(|c| c.0) == Some(crc64("EnlightenData")),
            || "root class is not EnlightenData".into(),
        )?;
        let bs = u32_at(d, o) as usize;
        check(bs == 20, || "signature block size".into())?;
        let signature = (u64_at(d, o + 4), u32_at(d, o + 12), u32_at(d, o + 16));
        check(signature.1 == 0x2938_4756, || "signature magic".into())?;
        o += bs;
        let (bs, ln) = (u32_at(d, o) as usize, u32_at(d, o + 4) as usize);
        check(bs == ln + 8, || "name block".into())?;
        let name: String = d[o + 8..o + 8 + ln].iter().map(|&c| c as char).collect();
        o += bs;
        let blob = |o: usize| -> Result<(usize, &[u8])> {
            let (bs, ln) = (u32_at(d, o) as usize, u32_at(d, o + 4) as usize);
            check(bs == ln + 8 && o + bs <= d.len(), || {
                "blob block size".into()
            })?;
            Ok((o + bs, &d[o + 8..o + 8 + ln]))
        };
        let end = o + u32_at(d, o) as usize;
        let cnt = u32_at(d, o + 4) as usize;
        o += 8;
        let mut systems = Vec::with_capacity(cnt);
        for i in 0..cnt {
            let (name, env) = (u64_at(d, o), u64_at(d, o + 8));
            o += 16;
            let mut bl: [&[u8]; 4] = [&[]; 4];
            for b in bl.iter_mut() {
                let (no, x) = blob(o)?;
                o = no;
                *b = x;
            }
            let s = SystemData::from_blobs(i, name, env, bl)?;
            systems.push(s);
        }
        check(o == end, || "system array size".into())?;
        let end = o + u32_at(d, o) as usize;
        let cnt = u32_at(d, o + 4) as usize;
        o += 8;
        let mut probes = Vec::with_capacity(cnt);
        for _ in 0..cnt {
            let env = u64_at(d, o);
            o += 8;
            let (no, b) = blob(o)?;
            o = no;
            probes.push(ProbeData::from_blob(env, b)?);
        }
        check(o == end && o == d.len(), || {
            "probe array / trailing bytes".into()
        })?;
        Ok(EnlightenData {
            signature,
            name,
            classes,
            systems,
            probes,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::Aligned;

    // The one unsafe view of the loader: the bytes come back as given, 16-byte
    // aligned, for every length around a word boundary.
    #[test]
    fn aligned_bytes_round_trip() {
        for n in [0usize, 1, 15, 16, 17, 33] {
            let src: Vec<u8> = (0..n as u8).collect();
            let a = Aligned::new(&src);
            assert_eq!(a.bytes(), &src[..]);
            assert_eq!(a.len(), n);
            assert_eq!(a.bytes().as_ptr() as usize % 16, 0);
        }
    }
}
