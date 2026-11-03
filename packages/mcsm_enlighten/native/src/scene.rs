//! A scene's Enlighten systems and their per-frame state, run in the exe's
//! job order (formats/s2/enlighten.md "Where it runs"): every system's
//! input lighting job, then every system's solve job (each reads the input
//! lighting of the systems it depends on, by GUID) with its bounce update.

use crate::bounce::resample_bounce_in;
use crate::enl::{EnlightenData, SystemData};
use crate::exe_tables::DirTable;
use crate::input::{direct_input_lighting_in, input_lighting, LitLight, Materials};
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
    /// The worker threads the jobs run on, as the exe runs them on its job
    /// threads; None runs everything on the calling thread.
    pool: Option<rayon::ThreadPool>,
}

/// One system's input job: its data, state, input lighting buffer and frame.
type Job<'a, 'f> = (
    ((&'a SystemData, &'a mut SystemState), &'a mut InputLighting),
    &'a SystemFrame<'f>,
);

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

    /// `threads` worker threads for the jobs (1 = the calling thread only);
    /// a big system's solve is split into that many segment ranges.
    pub fn with_threads(data: EnlightenData, dirs: DirTable, threads: usize) -> Scene {
        let pool = (threads > 1)
            .then(|| {
                rayon::ThreadPoolBuilder::new()
                    .num_threads(threads)
                    .thread_name(|i| format!("enlighten-{i}"))
                    .build()
                    .ok()
            })
            .flatten();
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
            pool,
        }
    }

    /// The input lighting jobs of all systems; with a pool, the systems and
    /// their clusters run as parallel tasks.
    pub fn input_jobs(&mut self, frames: &[SystemFrame]) {
        use rayon::prelude::*;
        let bounce_scale = self.bounce_scale;
        let par = self.pool.is_some();
        let job = |(((s, st), ilb), f): Job<'_, '_>| {
            direct_input_lighting_in(&s.iw, &f.lights, &mut st.incident, par);
            input_lighting(
                &s.iw,
                &st.incident,
                &f.materials,
                &st.bounce,
                bounce_scale,
                &mut ilb.entries,
            );
        };
        let systems = &self.data.systems;
        let (state, ilbs) = (&mut self.state, &mut self.ilbs);
        match &self.pool {
            None => systems
                .iter()
                .zip(state.iter_mut())
                .zip(ilbs.iter_mut())
                .zip(frames)
                .for_each(job),
            Some(pool) => pool.install(|| {
                systems
                    .par_iter()
                    .zip(state.par_iter_mut())
                    .zip(ilbs.par_iter_mut())
                    .zip(frames.par_iter())
                    .for_each(job)
            }),
        }
    }

    /// The solve jobs of all systems (output cleared first, then the solve
    /// and the bounce update); with a pool, the systems, their segment
    /// ranges and their bounce clusters run as parallel tasks.
    pub fn solve_jobs(&mut self) {
        use rayon::prelude::*;
        let refs: Vec<&InputLighting> = self.ilbs.iter().collect();
        let (dirs, params, par) = (&self.dirs, self.params, self.pool.is_some());
        let job = |(s, st): (&SystemData, &mut SystemState)| {
            let w = s.core.width() as usize;
            let h = s.core.height() as usize;
            st.output.fill(0);
            let (irr, dir) = st.output.split_at_mut(w * h * 4);
            let list = input_list(&s.core, &refs);
            if solve(&s.core, &list, dirs, params, &mut st.scratch, irr, dir, w).is_ok() {
                resample_bounce_in(&s.core, irr, 4 * w, params.scale, &mut st.bounce, par);
            }
        };
        let systems = &self.data.systems;
        let state = &mut self.state;
        match &self.pool {
            None => systems.iter().zip(state.iter_mut()).for_each(job),
            Some(pool) => {
                pool.install(|| systems.par_iter().zip(state.par_iter_mut()).for_each(job))
            }
        }
    }

    /// One frame: input lighting, then solve and bounce.
    pub fn frame(&mut self, frames: &[SystemFrame]) {
        self.input_jobs(frames);
        self.solve_jobs();
    }
}
