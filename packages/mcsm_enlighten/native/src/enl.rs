//! The `.enl` file (docs/formats/enlighten.md): an MSV6 meta stream whose
//! root `EnlightenData` holds the systems' and probe sets' Enlighten 3.05
//! objects, each one length-prefixed blob = the object's struct image and
//! its data blocks. The loader keeps every blob as shipped, 16-byte aligned
//! in memory as the exe's allocations are, and records where each data
//! block starts the way the exe's load fix-ups (0x1401f9740 RadSystemCore,
//! 0x1401f9590 InputWorkspace, 0x1401e4b80 ClusterAlbedo, 0x1401f9640
//! RadProbeSetCore) point the stale pointers: the first non-empty block at
//! the next 16-byte boundary after the header, each later one at the next
//! boundary after the previous block; the blob must end exactly there or at
//! the next boundary.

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

/// RadSystemCore: 0x70-byte header, blocks at +0x30 (RadiosityPrecomp
/// `GESG`), +0x40, +0x50 (ResamplingData `GERD`), +0x60 [EXE 0x1401f9740].
pub struct RadSystemCore {
    pub obj: Object,
    /// u32s at +0x10..+0x30: width, height, ?, ?, valid pixels, 16,
    /// directional flag, 0.
    pub meta: [u32; 8],
}

impl RadSystemCore {
    fn parse(b: &[u8]) -> Result<Self> {
        let obj = Object::new(b, 0x70, &[0x30, 0x40, 0x50, 0x60], "RadSystemCore")?;
        let mut meta = [0u32; 8];
        for (i, m) in meta.iter_mut().enumerate() {
            *m = u32_at(b, 0x10 + 4 * i);
        }
        let s = RadSystemCore { obj, meta };
        let rp = &s.obj.blocks[0];
        check(rp.data.is_some(), || {
            "RadSystemCore: RadiosityPrecomp empty".into()
        })?;
        check(rp.ty == 1, || {
            format!("RadSystemCore: RadiosityPrecomp type {}", rp.ty)
        })?;
        let d = s.gesg();
        check(&d[..4] == b"GESG", || {
            "RadSystemCore: GESG signature".into()
        })?;
        check(u32_at(d, 4) == 0x25, || {
            format!("RadSystemCore: RadiosityPrecomp version {}", u32_at(d, 4))
        })?;
        // 0x140b0c7b0: u16 +0x10 == width, +0x12 == height, +0x18 == valid pixels
        check(
            u16_at(d, 0x10) as u32 == meta[0] && u16_at(d, 0x12) as u32 == meta[1],
            || "RadSystemCore: GESG size != meta".into(),
        )?;
        check(u32_at(d, 0x18) == meta[4], || {
            "RadSystemCore: GESG +0x18 != meta +0x20".into()
        })?;
        check(meta[4] <= meta[0] * meta[1], || {
            "RadSystemCore: more valid pixels than output texels".into()
        })?;
        let rd = &s.obj.blocks[2];
        if rd.data.is_some() {
            check(rd.ty == 27, || {
                format!("RadSystemCore: block +0x50 type {}", rd.ty)
            })?;
            let g = s.gerd();
            check(&g[..4] == b"GERD" && u32_at(g, 4) == 2, || {
                "RadSystemCore: GERD v2".into()
            })?;
            check(u32_at(g, 12) == u32_at(d, 8) + 1, || {
                "RadSystemCore: GERD +0xc != GESG +8 + 1".into()
            })?;
        }
        for i in [1, 3] {
            check(s.obj.blocks[i].data.is_none(), || {
                format!(
                    "RadSystemCore: unexpected block at +0x{:x}",
                    s.obj.blocks[i].rec
                )
            })?;
        }
        Ok(s)
    }

    pub fn width(&self) -> u32 {
        self.meta[0]
    }

    pub fn height(&self) -> u32 {
        self.meta[1]
    }

    pub fn valid_pixels(&self) -> u32 {
        self.meta[4]
    }

    /// Bytes of solver workspace the solve job allocates (+0x1c).
    pub fn workspace_size(&self) -> u32 {
        u32_at(self.obj.bytes(), 0x1c)
    }

    pub fn has_directional(&self) -> bool {
        self.obj.bytes()[0x28] != 0
    }

    /// The RadiosityPrecomp (`GESG`) block.
    pub fn gesg(&self) -> &[u8] {
        self.obj.block(0)
    }

    /// The ResamplingData (`GERD`) block (empty if absent).
    pub fn gerd(&self) -> &[u8] {
        self.obj.block(2)
    }

    /// RadiosityPrecomp's solver-path flag (`cmp word [core+0x3e], 0`,
    /// 0x140b17309): 1 in every shipped system.
    pub fn precomp_flag(&self) -> u16 {
        self.obj.blocks[0].flag
    }

    /// CalcRequiredPersistentDataSize 0x140b14250: GESG +8 × 4 + 8.
    pub fn persistent_size(&self) -> usize {
        u32_at(self.gesg(), 8) as usize * 4 + 8
    }
}

/// InputWorkspace: 0x50-byte header, blocks at +0x10 (InputWorkspacePrecomp,
/// `GEIW` at +0x20), +0x20 (ProjectedPointData, empty), +0x30 (22), +0x40
/// (23) [EXE 0x1401f9590].
pub struct InputWorkspace {
    pub obj: Object,
}

impl InputWorkspace {
    fn parse(b: &[u8]) -> Result<Self> {
        let obj = Object::new(b, 0x50, &[0x10, 0x20, 0x30, 0x40], "InputWorkspace")?;
        let s = InputWorkspace { obj };
        let p = &s.obj.blocks[0];
        check(p.data.is_some() && p.ty == 4, || {
            "InputWorkspace: precomp block".into()
        })?;
        let d = s.precomp();
        check(&d[0x20..0x24] == b"GEIW", || {
            "InputWorkspace: GEIW signature".into()
        })?;
        let (pts, clusters, nodes) = (s.points(), s.clusters(), s.nodes());
        let offs: Vec<usize> = (0x30..0x48)
            .step_by(4)
            .map(|o| u32_at(d, o) as usize)
            .collect();
        let (o_pos, o_box, o_38, o_3c, o_40, o_tree) =
            (offs[0], offs[1], offs[2], offs[3], offs[4], offs[5]);
        check(o_pos == 0x50, || {
            format!("InputWorkspace: positions offset {o_pos}")
        })?;
        check(o_box == o_pos + 4 * pts, || {
            "InputWorkspace: cluster boxes offset".into()
        })?;
        check(o_38 == o_box + 32 * clusters, || {
            "InputWorkspace: +0x38 offset".into()
        })?;
        check(
            o_38 <= o_3c && o_3c <= o_40 && o_40 <= o_tree && o_tree < d.len(),
            || "InputWorkspace: offsets not increasing".into(),
        )?;
        let t = &d[o_tree..];
        check(&t[..4] == b"GEDG", || {
            "InputWorkspace: GEDG sub-block at +0x44".into()
        })?;
        check(u32_at(t, 8) as usize == clusters, || {
            "InputWorkspace: GEDG cluster count".into()
        })?;
        check(
            u32_at(t, 8) as usize + u32_at(t, 12) as usize == nodes,
            || "InputWorkspace: GEDG counts != +0x2c".into(),
        )?;
        let quads: usize = t[0x10..0x10 + clusters].iter().map(|&q| q as usize).sum();
        check(quads * 4 == pts, || {
            "InputWorkspace: per-cluster point groups != points".into()
        })?;
        check(
            s.obj.blocks[1].data.is_none() && s.obj.blocks[1].ty == 15,
            || "InputWorkspace: ProjectedPointData".into(),
        )?;
        for (i, ty, stride) in [(2usize, 22u16, 16usize), (3, 23, 32)] {
            let x = &s.obj.blocks[i];
            check(x.data.is_some() && x.ty == ty, || {
                format!("InputWorkspace: block type {ty}")
            })?;
            let xd = s.obj.block(i);
            check(
                u32_at(xd, 0) as usize == clusters && x.len == 16 + stride * clusters,
                || format!("InputWorkspace: block {ty} size"),
            )?;
        }
        Ok(s)
    }

    /// The InputWorkspacePrecomp block.
    pub fn precomp(&self) -> &[u8] {
        self.obj.block(0)
    }

    /// GetNumberOfPointsInInputWorkspace 0x140b15740.
    pub fn points(&self) -> usize {
        u32_at(self.precomp(), 0x24) as usize
    }

    pub fn clusters(&self) -> usize {
        u32_at(self.precomp(), 0x28) as usize
    }

    pub fn nodes(&self) -> usize {
        u32_at(self.precomp(), 0x2c) as usize
    }

    /// The `GEDG` sub-block.
    pub fn gedg(&self) -> &[u8] {
        let d = self.precomp();
        &d[u32_at(d, 0x44) as usize..]
    }

    /// GEDG's second count K.
    pub fn gedg_k(&self) -> usize {
        u32_at(self.gedg(), 12) as usize
    }

    /// Entries of the input lighting buffer: clusters + 1 + K
    /// (CalcInputLightingBufferSize 0x140b140b0).
    pub fn input_lighting_entries(&self) -> usize {
        self.clusters() + 1 + self.gedg_k()
    }

    pub fn bbox(&self) -> ([f32; 3], [f32; 3]) {
        let d = self.precomp();
        (
            [f32_at(d, 0), f32_at(d, 4), f32_at(d, 8)],
            [f32_at(d, 0x10), f32_at(d, 0x14), f32_at(d, 0x18)],
        )
    }
}

/// ClusterAlbedoWorkspaceMaterialData: 0x30-byte header, blocks at +0x10
/// (ClusterMaterials) and +0x20 (MaterialGuids) [EXE 0x1401e4b80].
pub struct ClusterAlbedo {
    pub obj: Object,
}

impl ClusterAlbedo {
    fn parse(b: &[u8]) -> Result<Self> {
        let obj = Object::new(b, 0x30, &[0x10, 0x20], "ClusterAlbedoWorkspaceMaterialData")?;
        let s = ClusterAlbedo { obj };
        let (cm, mg) = (&s.obj.blocks[0], &s.obj.blocks[1]);
        check(cm.data.is_some() && cm.ty == 6, || {
            "CAWM: ClusterMaterials".into()
        })?;
        check(mg.data.is_some() && mg.ty == 8, || {
            "CAWM: MaterialGuids".into()
        })?;
        check(
            u32_at(s.materials(), 0) as usize == cm.len && u32_at(s.guids(), 0) as usize == mg.len,
            || "CAWM: self sizes".into(),
        )?;
        Ok(s)
    }

    pub fn materials(&self) -> &[u8] {
        self.obj.block(0)
    }

    pub fn guids(&self) -> &[u8] {
        self.obj.block(1)
    }

    pub fn entries(&self) -> usize {
        u32_at(self.materials(), 4) as usize
    }

    pub fn clusters(&self) -> usize {
        u32_at(self.materials(), 8) as usize
    }

    pub fn material_guids(&self) -> usize {
        u32_at(self.guids(), 0x24) as usize
    }
}

/// PrecomputedVisibilityData: flat, `GEVS` v4 [EXE 0x140b0c6b0, 0x140b24e20].
pub struct Visibility {
    pub blob: Aligned,
}

impl Visibility {
    fn parse(b: &[u8]) -> Result<Self> {
        check(b.len() >= 0x30 && &b[..4] == b"GEVS", || {
            "Visibility: GEVS signature".into()
        })?;
        check(u32_at(b, 4) == 4, || "Visibility: version".into())?;
        check(
            u32_at(b, 0x28) as usize + u32_at(b, 0x2c) as usize == b.len(),
            || "Visibility: size fields != blob".into(),
        )?;
        Ok(Visibility {
            blob: Aligned::new(b),
        })
    }

    pub fn bytes(&self) -> &[u8] {
        self.blob.bytes()
    }

    pub fn guid(&self) -> (u64, u64) {
        guid_at(self.bytes(), 8)
    }

    pub fn kind(&self) -> u32 {
        u32_at(self.bytes(), 0x1c)
    }
}

/// RadProbeSetCore: 0xd0-byte header, blocks at +0x80..+0xc0 (+0x90 =
/// EntireProbeSetPrecomp `GESH`) [EXE 0x1401f9640].
pub struct RadProbeSetCore {
    pub obj: Object,
}

impl RadProbeSetCore {
    fn parse(b: &[u8]) -> Result<Self> {
        let obj = Object::new(b, 0xd0, &[0x80, 0x90, 0xa0, 0xb0, 0xc0], "RadProbeSetCore")?;
        let s = RadProbeSetCore { obj };
        let e = &s.obj.blocks[1];
        check(e.data.is_some() && e.ty == 24, || {
            "ProbeSet: EntireProbeSetPrecomp".into()
        })?;
        let g = s.gesh();
        check(&g[..4] == b"GESH" && u32_at(g, 4) == 0x27, || {
            "ProbeSet: GESH v0x27".into()
        })?;
        Ok(s)
    }

    pub fn gesh(&self) -> &[u8] {
        self.obj.block(1)
    }

    pub fn probes(&self) -> usize {
        u32_at(self.obj.bytes(), 0x10) as usize
    }

    pub fn probes_output(&self) -> usize {
        u32_at(self.obj.bytes(), 0x14) as usize
    }

    pub fn is_octree(&self) -> bool {
        let b = &self.obj.blocks[2];
        b.data.is_some() && b.ty == 17
    }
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
}

/// `EnlightenProbeData`.
pub struct ProbeData {
    pub env: u64,
    pub core: RadProbeSetCore,
    pub size: usize,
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
            probes.push(ProbeData {
                env,
                core: RadProbeSetCore::parse(b)?,
                size: b.len(),
            });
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
