//! The five Enlighten objects an `.enl` holds, each checked as it loads
//! (formats/s2/enlighten.md "Enlighten objects").

use super::{check, f32_at, guid_at, u16_at, u32_at, Aligned, Object, Result};

/// RadSystemCore: 0x70-byte header, blocks at +0x30 (RadiosityPrecomp
/// `GESG`), +0x40, +0x50 (ResamplingData `GERD`), +0x60
/// (formats/s2/enlighten.md "RadSystemCore").
pub struct RadSystemCore {
    pub obj: Object,
    /// u32s at +0x10..+0x30: width, height, ?, ?, valid pixels, 16,
    /// directional flag, 0.
    pub meta: [u32; 8],
}

impl RadSystemCore {
    pub(super) fn parse(b: &[u8]) -> Result<Self> {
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
        // the exe's RadiosityPrecomp validator: u16 +0x10 == width,
        // +0x12 == height, +0x18 == valid pixels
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

    /// RadiosityPrecomp's record flag, which picks SolveIrradianceTask's
    /// solver path: 1 in every shipped system.
    pub fn precomp_flag(&self) -> u16 {
        self.obj.blocks[0].flag
    }

    /// CalcRequiredPersistentDataSize: GESG +8 × 4 + 8.
    pub fn persistent_size(&self) -> usize {
        u32_at(self.gesg(), 8) as usize * 4 + 8
    }
}

/// InputWorkspace: 0x50-byte header, blocks at +0x10 (InputWorkspacePrecomp,
/// `GEIW` at +0x20), +0x20 (ProjectedPointData, empty), +0x30 (22), +0x40
/// (23) (formats/s2/enlighten.md "InputWorkspace").
pub struct InputWorkspace {
    pub obj: Object,
}

impl InputWorkspace {
    pub(super) fn parse(b: &[u8]) -> Result<Self> {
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

    /// GetNumberOfPointsInInputWorkspace.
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
    /// (CalcInputLightingBufferSize).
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
/// (ClusterMaterials) and +0x20 (MaterialGuids).
pub struct ClusterAlbedo {
    pub obj: Object,
}

impl ClusterAlbedo {
    pub(super) fn parse(b: &[u8]) -> Result<Self> {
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

/// PrecomputedVisibilityData: flat, `GEVS` v4.
pub struct Visibility {
    pub blob: Aligned,
}

impl Visibility {
    pub(super) fn parse(b: &[u8]) -> Result<Self> {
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
/// EntireProbeSetPrecomp `GESH`).
pub struct RadProbeSetCore {
    pub obj: Object,
}

impl RadProbeSetCore {
    pub(super) fn parse(b: &[u8]) -> Result<Self> {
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
