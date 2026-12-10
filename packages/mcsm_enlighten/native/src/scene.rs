//! A scene's Enlighten systems and their per-frame state, run in the exe's
//! job order (formats/s2/enlighten.md "Where it runs"): every system's
//! input lighting job, then every system's solve job (each reads the input
//! lighting of the systems it depends on, by GUID) with its bounce update.

use crate::bounce::resample_bounce_in;
use crate::enl::{EnlightenData, SystemData};
use crate::exe_tables::{DirTable, ShTable};
use crate::input::{direct_input_lighting_in, input_lighting, LitLight, Materials};
use crate::probes::{probe_input_list, solve_probes_in, ProbeScratch};
use crate::solve::{input_list, solve, InputLighting, Scratch, SolveParams};

/// One system's buffers (RenderEnlightenSystem's).
pub struct SystemState {
    pub incident: Vec<[f32; 4]>,
    pub bounce: Vec<[f32; 4]>,
    /// The EnlightenTexture's two slices (irradiance, directional), RGBA8,
    /// width × height each, twice: frame n solves into `outputs[n & 1]`, so
    /// the look can upload the last frame's while the next one solves.
    pub outputs: [Vec<u8>; 2],
    /// The buffer the last solve wrote.
    pub cur: usize,
    /// True when the last solve wrote the same bytes as the solve before it.
    pub same: bool,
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
    /// Frames run so far; frame n writes output buffer n & 1.
    pub frames: u64,
    /// The probe solve's SH basis; without it no probe set is solved.
    pub sh: Option<ShTable>,
    /// Each probe set's L1 SH of the last frame (probes_output × 12 floats:
    /// R, G, B × 4 coefficients), as the probe set job writes
    /// RenderEnlightenProbeSet's output (formats/s2/enlighten.md "Probes").
    pub probe_out: Vec<Vec<f32>>,
    probe_scratch: Vec<ProbeScratch>,
    /// The scene's probe mesh, where probe-lit meshes locate themselves.
    pub probe_mesh: Option<crate::probe_mesh::ProbeMesh>,
    /// The next frame's lights and visibility equal the last frame's, so
    /// its incident lighting would be the same bits: DoDirectInputLighting
    /// is skipped and the buffers kept, as the exe skips it on an unchanged
    /// light hash (formats/s2/enlighten.md "Buffers").
    pub lights_unchanged: bool,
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
            outputs: [vec![0; 2 * w * h * 4], vec![0; 2 * w * h * 4]],
            cur: 1,
            same: false,
            scratch: Scratch::with_threads(threads),
        }
    }

    /// The last frame's output (both slices).
    pub fn output(&self) -> &[u8] {
        &self.outputs[self.cur]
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
            frames: 0,
            lights_unchanged: false,
            sh: None,
            probe_out: Vec::new(),
            probe_scratch: Vec::new(),
            probe_mesh: None,
        }
    }

    /// Solves the probe sets every frame with `sh`, as the exe runs one probe
    /// set job per set after the input jobs.
    pub fn with_probes(mut self, sh: ShTable) -> Scene {
        self.probe_out = self
            .data
            .probes
            .iter()
            .map(|p| vec![0.0; 12 * p.core.probes_output()])
            .collect();
        self.probe_scratch = self
            .data
            .probes
            .iter()
            .map(|_| ProbeScratch::default())
            .collect();
        self.sh = Some(sh);
        self
    }

    /// The probe set jobs: each set's SH from the input lighting buffers of
    /// the frame (the workspaces it names, by GUID).
    pub fn probe_jobs(&mut self) {
        let Some(sh) = &self.sh else { return };
        let refs: Vec<&InputLighting> = self.ilbs.iter().collect();
        let par = self.pool.is_some();
        let probes = &self.data.probes;
        let (outs, scratch) = (&mut self.probe_out, &mut self.probe_scratch);
        let mut run = || {
            for ((p, out), sc) in probes.iter().zip(outs.iter_mut()).zip(scratch.iter_mut()) {
                let list = probe_input_list(&p.core, &refs);
                solve_probes_in(&p.core, &list, sh, sc, out, par);
            }
        };
        match &self.pool {
            None => run(),
            Some(pool) => pool.install(run),
        }
    }

    /// The input lighting jobs of all systems; with a pool, the systems and
    /// their clusters run as parallel tasks.
    pub fn input_jobs(&mut self, frames: &[SystemFrame]) {
        use rayon::prelude::*;
        let bounce_scale = self.bounce_scale;
        let par = self.pool.is_some();
        let direct = !self.lights_unchanged;
        let job = |(((s, st), ilb), f): Job<'_, '_>| {
            if direct {
                direct_input_lighting_in(&s.iw, &f.lights, &mut st.incident, par);
            }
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
        let cur = (self.frames & 1) as usize;
        let job = |(s, st): (&SystemData, &mut SystemState)| {
            let w = s.core.width() as usize;
            let h = s.core.height() as usize;
            st.cur = cur;
            let out = &mut st.outputs[cur];
            out.fill(0);
            let (irr, dir) = out.split_at_mut(w * h * 4);
            let list = input_list(&s.core, &refs);
            if solve(&s.core, &list, dirs, params, &mut st.scratch, irr, dir, w).is_ok() {
                resample_bounce_in(&s.core, irr, 4 * w, params.scale, &mut st.bounce, par);
            }
            st.same = st.outputs[0] == st.outputs[1];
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

    /// One frame: input lighting, then solve and bounce, and the probes.
    pub fn frame(&mut self, frames: &[SystemFrame]) {
        self.input_jobs(frames);
        self.solve_jobs();
        self.probe_jobs();
        self.frames += 1;
    }
}

fn put_floats(out: &mut Vec<u8>, v: &[[f32; 4]]) {
    for e in v {
        for x in e {
            out.extend_from_slice(&x.to_le_bytes());
        }
    }
}

fn get_floats(b: &[u8], at: &mut usize, v: &mut [[f32; 4]]) -> Option<()> {
    let n = 16 * v.len();
    let src = b.get(*at..*at + n)?;
    for (e, c) in v.iter_mut().zip(src.chunks_exact(16)) {
        for (k, x) in e.iter_mut().enumerate() {
            *x = f32::from_le_bytes(c[4 * k..4 * k + 4].try_into().unwrap());
        }
    }
    *at += n;
    Some(())
}

impl Scene {
    /// The state a frame carries into the next (formats/s2/enlighten.md
    /// "The per-frame maths"): each system's bounce buffer, which the next
    /// input lighting adds back, its input lighting buffer, whose lane 3 is
    /// the change since the last frame, and the last output, which the look
    /// shows until the next solve. The solver's persistent data feeds only
    /// an early-out the job disables, and the incident lighting is rebuilt
    /// from the lights every frame, so nothing else carries over.
    pub fn save_state(&self, out: &mut Vec<u8>) {
        out.clear();
        out.extend_from_slice(b"ENLS");
        out.extend_from_slice(&1u32.to_le_bytes());
        out.extend_from_slice(&self.frames.to_le_bytes());
        out.extend_from_slice(&(self.state.len() as u32).to_le_bytes());
        for (st, ilb) in self.state.iter().zip(&self.ilbs) {
            out.push(st.cur as u8);
            put_floats(out, &st.bounce);
            put_floats(out, &ilb.entries);
            out.extend_from_slice(st.output());
        }
    }

    /// Restores [save_state]'s bytes; false (and the state unchanged) when
    /// they don't fit this scene.
    pub fn load_state(&mut self, b: &[u8]) -> bool {
        let fits = (|| -> Option<()> {
            let mut at = 20;
            (b.get(..4)? == b"ENLS").then_some(())?;
            (u32::from_le_bytes(b.get(4..8)?.try_into().ok()?) == 1).then_some(())?;
            let n = u32::from_le_bytes(b.get(16..20)?.try_into().ok()?) as usize;
            (n == self.state.len()).then_some(())?;
            for (st, ilb) in self.state.iter().zip(&self.ilbs) {
                at += 1 + 16 * (st.bounce.len() + ilb.entries.len()) + st.outputs[0].len();
            }
            (at == b.len()).then_some(())
        })();
        if fits.is_none() {
            return false;
        }
        self.frames = u64::from_le_bytes(b[8..16].try_into().unwrap());
        let mut at = 20;
        for (st, ilb) in self.state.iter_mut().zip(self.ilbs.iter_mut()) {
            st.cur = (b[at] & 1) as usize;
            st.same = false;
            at += 1;
            get_floats(b, &mut at, &mut st.bounce);
            get_floats(b, &mut at, &mut ilb.entries);
            let n = st.outputs[0].len();
            st.outputs[st.cur].copy_from_slice(&b[at..at + n]);
            at += n;
        }
        // The probe SH is a function of the restored input lighting alone.
        self.probe_jobs();
        true
    }
}
