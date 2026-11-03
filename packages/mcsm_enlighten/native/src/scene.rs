//! A scene's Enlighten systems and their per-frame state, run in the exe's
//! job order (formats/s2/enlighten.md "Where it runs"): every system's
//! input lighting job, then every system's solve job (each reads the input
//! lighting of the systems it depends on, by GUID) with its bounce update.

use crate::bounce::resample_bounce;
use crate::enl::{EnlightenData, SystemData};
use crate::exe_tables::DirTable;
use crate::input::{direct_input_lighting, input_lighting, LitLight, Materials};
use crate::solve::{input_list, solve, InputLighting, Scratch, SolveParams};

/// One system's buffers (RenderEnlightenSystem's).
pub struct SystemState {
    pub incident: Vec<[f32; 4]>,
    pub bounce: Vec<[f32; 4]>,
    /// The EnlightenTexture's two slices (irradiance, directional), RGBA8,
    /// width × height each.
    pub output: Vec<u8>,
    scratch: Scratch,
}

/// Per-system inputs of a frame.
pub struct SystemFrame<'a> {
    pub lights: Vec<LitLight<'a>>,
    pub materials: Materials<'a>,
}

pub struct Scene {
    pub data: EnlightenData,
    pub dirs: DirTable,
    pub state: Vec<SystemState>,
    /// Each system's input lighting buffer (apart from the rest so a solve
    /// can read all of them while writing its own output).
    pub ilbs: Vec<InputLighting>,
    pub params: SolveParams,
    /// The bounce weight the input job passes (0.9; formats/s2/enlighten.md
    /// "Jobs").
    pub bounce_scale: f32,
}

impl SystemState {
    fn new(s: &SystemData, threads: usize) -> Self {
        let (w, h) = (s.core.width() as usize, s.core.height() as usize);
        SystemState {
            incident: vec![[0.0; 4]; s.iw.clusters()],
            bounce: vec![[0.0; 4]; s.iw.clusters()],
            output: vec![0; 2 * w * h * 4],
            scratch: Scratch::with_threads(threads),
        }
    }
}

impl Scene {
    pub fn new(data: EnlightenData, dirs: DirTable) -> Scene {
        Scene::with_threads(data, dirs, 1)
    }

    /// `threads` workers per system solve (1 = the calling thread only).
    pub fn with_threads(data: EnlightenData, dirs: DirTable, threads: usize) -> Scene {
        let state = data
            .systems
            .iter()
            .map(|s| SystemState::new(s, threads))
            .collect();
        let ilbs = data
            .systems
            .iter()
            .map(|s| InputLighting {
                guid: s.iw.obj.guid(),
                entries: vec![[0.0; 4]; s.iw.input_lighting_entries()],
            })
            .collect();
        Scene {
            data,
            dirs,
            state,
            ilbs,
            params: SolveParams::default(),
            bounce_scale: 0.9,
        }
    }

    /// The input lighting jobs of all systems.
    pub fn input_jobs(&mut self, frames: &[SystemFrame]) {
        for (((s, st), ilb), f) in self
            .data
            .systems
            .iter()
            .zip(&mut self.state)
            .zip(&mut self.ilbs)
            .zip(frames)
        {
            direct_input_lighting(&s.iw, &f.lights, &mut st.incident);
            input_lighting(
                &s.iw,
                &st.incident,
                &f.materials,
                &st.bounce,
                self.bounce_scale,
                &mut ilb.entries,
            );
        }
    }

    /// The solve jobs of all systems (output cleared first, then the solve
    /// and the bounce update).
    pub fn solve_jobs(&mut self) {
        let refs: Vec<&InputLighting> = self.ilbs.iter().collect();
        for (s, st) in self.data.systems.iter().zip(&mut self.state) {
            let w = s.core.width() as usize;
            let h = s.core.height() as usize;
            st.output.fill(0);
            let (irr, dir) = st.output.split_at_mut(w * h * 4);
            let list = input_list(&s.core, &refs);
            if solve(
                &s.core,
                &list,
                &self.dirs,
                self.params,
                &mut st.scratch,
                irr,
                dir,
                w,
            )
            .is_ok()
            {
                resample_bounce(&s.core, irr, 4 * w, self.params.scale, &mut st.bounce);
            }
        }
    }

    /// One frame: input lighting, then solve and bounce.
    pub fn frame(&mut self, frames: &[SystemFrame]) {
        self.input_jobs(frames);
        self.solve_jobs();
    }
}
