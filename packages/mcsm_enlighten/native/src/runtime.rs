//! The per-frame Enlighten update as the S2 session runs it
//! (formats/s2/enlighten.md "Where it runs"): the main thread gathers the
//! scene's lights at its render build and hands them over; the jobs then run
//! off that thread (here a driver thread that runs every system's input job,
//! then every solve and bounce, on the scene's worker pool) while the main
//! thread goes on. The caller waits for a frame only when it next needs the
//! outputs or hands over new inputs; outputs are double-buffered, so frame
//! n's texture stays readable while frame n + 1 solves.
use crate::input::{falloff_table, Light, LitLight, Materials};
use crate::materials::{DynamicMaterials, MaterialChange, MaterialKind};
use crate::scene::{Scene, SystemFrame};
use crate::slice::SliceScene;
use crate::vis::{directional_visibility, VisCache};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Condvar, Mutex};
use std::thread::JoinHandle;

/// A gathered light as the session hands it over (the SDK's light types:
/// 0 spot, 1 point, 2 directional; formats/s2/enlighten.md "Lights as the
/// input job takes them").
#[derive(Clone, Copy, Debug, Default)]
#[repr(C)]
pub struct EnlLight {
    pub kind: u32,
    /// A directional light that casts shadows: its per-cluster visibility
    /// comes from `GEVS` each frame, as the update computes it. A shadowed
    /// point or spot light's visibility is the GPU duster pass's, handed
    /// over with `Frame::set_dust`.
    pub shadowed: u32,
    pub pos_or_dir: [f32; 3],
    pub colour: [f32; 4],
    pub r0: f32,
    pub radius: f32,
    pub falloff_exponent: f32,
    /// Spot only: direction and the full outer/inner cone angles (radians).
    pub spot_dir: [f32; 3],
    pub outer: f32,
    pub inner: f32,
}

impl EnlLight {
    /// The struct's bits, for telling a changed light from an unchanged one.
    fn bits(&self) -> [u32; 17] {
        let f = |v: f32| v.to_bits();
        let p = self.pos_or_dir;
        let c = self.colour;
        let d = self.spot_dir;
        [
            self.kind,
            self.shadowed,
            f(p[0]),
            f(p[1]),
            f(p[2]),
            f(c[0]),
            f(c[1]),
            f(c[2]),
            f(c[3]),
            f(self.r0),
            f(self.radius),
            f(self.falloff_exponent),
            f(d[0]),
            f(d[1]),
            f(d[2]),
            f(self.outer),
            f(self.inner),
        ]
    }

    fn to_light(self) -> Option<Light> {
        let p = self.pos_or_dir;
        Some(match self.kind {
            0 => Light::Spot {
                pos: p,
                dir: self.spot_dir,
                colour: self.colour,
                r0: self.r0,
                radius: self.radius,
                outer: self.outer,
                inner: self.inner,
                falloff: falloff_table(self.falloff_exponent),
            },
            1 => Light::Point {
                pos: p,
                colour: self.colour,
                r0: self.r0,
                radius: self.radius,
                falloff: falloff_table(self.falloff_exponent),
            },
            2 => Light::Directional {
                dir: p,
                colour: self.colour,
                per_cluster_vis: true,
            },
            _ => return None,
        })
    }
}

/// The scene and the inputs of the next frame. Every system's input job
/// takes the same gathered lights, as the exe's update gives each job the
/// whole list.
pub struct Frame {
    pub scene: Scene,
    /// The handed-over lights' bits, and whether they changed since the
    /// last frame ran (the visibility and incident lighting are functions
    /// of the lights alone, so unchanged lights keep them).
    handed: Vec<[u32; 17]>,
    changed: bool,
    lights: Vec<Light>,
    shadowed: Vec<bool>,
    vis: Vec<Vec<Vec<u8>>>,
    vis_cache: Vec<VisCache>,
    /// The duster visibility of each handed-over point or spot light per
    /// system (one bit per input point, the GPU pass's last read-back
    /// result; formats/s2/enlighten.md "Visibility"): empty until the
    /// renderer delivers one, which leaves the light fully visible.
    dust: Vec<Vec<Vec<u8>>>,
    /// Each system's dynamic materials and buffers.
    pub materials: Vec<DynamicMaterials>,
    /// Each system's input points as the duster pass reads them, made on
    /// first request (`input::duster_points`); they never change.
    duster_points: Vec<std::sync::OnceLock<Vec<f32>>>,
    /// The material changes queued since the last frame; every system's
    /// input job applies them all before its updates, as the exe hands each
    /// job the scene's queue (formats/s2/enlighten.md "Materials").
    pub queued: Vec<MaterialChange>,
}

impl Frame {
    pub fn new(scene: Scene) -> Frame {
        let n = scene.data.systems.len();
        let materials = scene
            .data
            .systems
            .iter()
            .map(|s| DynamicMaterials::new(&s.cawm))
            .collect();
        Frame {
            scene,
            handed: Vec::new(),
            changed: true,
            lights: Vec::new(),
            shadowed: Vec::new(),
            vis: vec![Vec::new(); n],
            vis_cache: (0..n).map(|_| VisCache::default()).collect(),
            dust: Vec::new(),
            duster_points: (0..n).map(|_| std::sync::OnceLock::new()).collect(),
            materials,
            queued: Vec::new(),
        }
    }

    pub fn set_lights(&mut self, ls: &[EnlLight]) {
        let same = ls.len() == self.handed.len()
            && ls.iter().zip(&self.handed).all(|(l, h)| l.bits() == *h);
        if same {
            return;
        }
        self.changed = true;
        if ls.len() != self.handed.len() {
            self.dust.clear();
        }
        self.handed.clear();
        self.handed.extend(ls.iter().map(EnlLight::bits));
        self.lights.clear();
        self.shadowed.clear();
        for l in ls {
            if let Some(light) = l.to_light() {
                self.lights.push(light);
                self.shadowed.push(l.kind == 2 && l.shadowed != 0);
            }
        }
    }

    /// Hands over light `j`'s duster visibility in system `i` (one bit per
    /// input point, rounded up to whole u32 words, as the GPU pass reads
    /// back); the exe copies the latest result each frame, so it stays until
    /// replaced or the light list changes. False when out of range.
    pub fn set_dust(&mut self, j: usize, i: usize, bits: &[u8]) -> bool {
        let Some(sys) = self.scene.data.systems.get(i) else {
            return false;
        };
        let words = sys.iw.points().div_ceil(32);
        if j >= self.lights.len() || bits.len() != 4 * words {
            return false;
        }
        let n = self.scene.data.systems.len();
        if self.dust.len() <= j {
            self.dust.resize(self.lights.len(), vec![Vec::new(); n]);
        }
        if self.dust[j][i] != bits {
            self.dust[j][i] = bits.to_vec();
            self.changed = true;
        }
        true
    }

    /// System `i`'s input points for the duster pass (8 floats per point),
    /// or None when out of range.
    pub fn duster_points(&self, i: usize) -> Option<&[f32]> {
        let sys = self.scene.data.systems.get(i)?;
        Some(self.duster_points[i].get_or_init(|| crate::input::duster_points(&sys.iw)))
    }

    /// One frame of every system (visibility, input lighting, solve,
    /// bounce).
    pub fn run(&mut self) {
        let n = self.scene.data.systems.len();
        for (s, m) in self.scene.data.systems.iter().zip(&mut self.materials) {
            for ch in &self.queued {
                m.apply(&s.cawm, ch);
            }
            m.update(&s.cawm);
        }
        self.queued.clear();
        self.scene.lights_unchanged = !self.changed;
        for i in 0..n {
            if !self.changed {
                break;
            }
            let sys = &self.scene.data.systems[i];
            let c = sys.iw.clusters();
            self.vis[i].resize(self.lights.len(), Vec::new());
            for (j, l) in self.lights.iter().enumerate() {
                if let (true, Light::Directional { dir, .. }) = (self.shadowed[j], l) {
                    self.vis[i][j].resize(c, 0);
                    directional_visibility(
                        &sys.vis,
                        c,
                        *dir,
                        &mut self.vis_cache[i],
                        &mut self.vis[i][j],
                    );
                }
            }
        }
        let frames: Vec<SystemFrame> = (0..n)
            .map(|i| SystemFrame {
                lights: self
                    .lights
                    .iter()
                    .enumerate()
                    .map(|(j, l)| LitLight {
                        light: l,
                        vis: if self.shadowed[j] {
                            Some(self.vis[i][j].as_slice())
                        } else {
                            self.dust
                                .get(j)
                                .and_then(|d| d.get(i))
                                .filter(|b| !b.is_empty())
                                .map(Vec::as_slice)
                        },
                    })
                    .collect(),
                materials: Materials {
                    albedo: &self.materials[i].albedo,
                    emissive: &self.materials[i].emissive,
                },
            })
            .collect();
        self.scene.frame(&frames);
        self.changed = false;
    }

    /// The state a snapshot keeps: the scene's (Scene::save_state), then
    /// each system's dynamic materials and the changes queued for the next
    /// frame, so a restore goes on with the same material history.
    pub fn save_state(&self, out: &mut Vec<u8>) {
        self.scene.save_state(out);
        let n = out.len() as u32;
        out.splice(0..0, n.to_le_bytes());
        for m in &self.materials {
            m.save(out);
        }
        out.extend_from_slice(&(self.queued.len() as u32).to_le_bytes());
        for c in &self.queued {
            out.extend_from_slice(&(c.kind as u32).to_le_bytes());
            out.extend_from_slice(&c.instance.to_le_bytes());
            out.extend_from_slice(&c.material.to_le_bytes());
            c.value
                .iter()
                .for_each(|x| out.extend_from_slice(&x.to_bits().to_le_bytes()));
        }
    }

    /// Restores [save_state]'s bytes; false (and nothing changed) when they
    /// don't fit this scene. The next frame recomputes the visibility and
    /// incident lighting from its lights.
    pub fn load_state(&mut self, b: &[u8]) -> bool {
        let Some(n) = b
            .get(..4)
            .map(|x| u32::from_le_bytes(x.try_into().unwrap()) as usize)
        else {
            return false;
        };
        let Some(sc) = b.get(4..4 + n) else {
            return false;
        };
        let mut mats = self.materials.clone();
        let mut at = 4 + n;
        for m in mats.iter_mut() {
            match b.get(at..).and_then(|r| m.load(r)) {
                Some(k) => at += k,
                None => return false,
            }
        }
        let Some(queued) = load_changes(&b[at..]) else {
            return false;
        };
        if !self.scene.load_state(sc) {
            return false;
        }
        self.materials = mats;
        self.queued = queued;
        self.changed = true;
        true
    }
}

fn load_changes(b: &[u8]) -> Option<Vec<MaterialChange>> {
    let u32_at =
        |o: usize| -> Option<u32> { Some(u32::from_le_bytes(b.get(o..o + 4)?.try_into().ok()?)) };
    let u64_at =
        |o: usize| -> Option<u64> { Some(u64::from_le_bytes(b.get(o..o + 8)?.try_into().ok()?)) };
    let n = u32_at(0)? as usize;
    (b.len() == 4 + 36 * n).then_some(())?;
    (0..n)
        .map(|i| {
            let o = 4 + 36 * i;
            Some(MaterialChange {
                kind: MaterialKind::from_u32(u32_at(o)?)?,
                instance: u64_at(o + 4)?,
                material: u64_at(o + 12)?,
                value: std::array::from_fn(|k| f32::from_bits(u32_at(o + 20 + 4 * k).unwrap_or(0))),
            })
        })
        .collect()
}

#[derive(Default)]
struct Ctl {
    go: bool,
    busy: bool,
    quit: bool,
}

struct Shared {
    frame: Mutex<Frame>,
    ctl: Mutex<Ctl>,
    cv: Condvar,
    /// The last frame's wall time on the driver thread, in nanoseconds.
    last_ns: AtomicU64,
}

/// The scene with its driver thread.
pub struct Runtime {
    shared: Arc<Shared>,
    driver: Option<JoinHandle<()>>,
}

impl Runtime {
    /// Opens a slice's scene directory with `threads` workers for the jobs
    /// (1: the driver thread alone).
    pub fn open(dir: &std::path::Path, threads: usize) -> crate::enl::Result<Runtime> {
        Self::of(SliceScene::load(dir)?, threads)
    }

    /// Opens a scene read through `files` ([`SliceScene::load_with`]).
    pub fn open_with(
        files: &dyn Fn(&str) -> crate::enl::Result<Vec<u8>>,
        threads: usize,
    ) -> crate::enl::Result<Runtime> {
        Self::of(SliceScene::load_with(files)?, threads)
    }

    /// Opens a scene read through `files` without its probe mesh, which
    /// [`Runtime::with`] sets later.
    pub fn open_without_probe_mesh(
        files: &dyn Fn(&str) -> crate::enl::Result<Vec<u8>>,
        threads: usize,
    ) -> crate::enl::Result<Runtime> {
        Self::of(SliceScene::load_without_probe_mesh(files)?, threads)
    }

    fn of(s: SliceScene, threads: usize) -> crate::enl::Result<Runtime> {
        let mut sc = Scene::with_threads(s.data, s.dirs, threads).with_probes(s.sh);
        sc.probe_mesh = s.probe_mesh;
        Ok(Runtime::new(sc))
    }

    pub fn new(scene: Scene) -> Runtime {
        let shared = Arc::new(Shared {
            frame: Mutex::new(Frame::new(scene)),
            ctl: Mutex::new(Ctl::default()),
            cv: Condvar::new(),
            last_ns: AtomicU64::new(0),
        });
        let sh = shared.clone();
        let driver = std::thread::Builder::new()
            .name("enlighten-update".into())
            .spawn(move || loop {
                {
                    let mut c = sh.ctl.lock().unwrap();
                    while !c.go && !c.quit {
                        c = sh.cv.wait(c).unwrap();
                    }
                    if c.quit {
                        return;
                    }
                    c.go = false;
                }
                let t = std::time::Instant::now();
                sh.frame.lock().unwrap().run();
                sh.last_ns
                    .store(t.elapsed().as_nanos() as u64, Ordering::Relaxed);
                sh.ctl.lock().unwrap().busy = false;
                sh.cv.notify_all();
            })
            .ok();
        Runtime { shared, driver }
    }

    /// The last frame's wall time on the driver thread (ns).
    pub fn last_frame_ns(&self) -> u64 {
        self.shared.last_ns.load(Ordering::Relaxed)
    }

    /// Blocks until the frame begun last has finished.
    pub fn wait(&self) {
        let mut c = self.shared.ctl.lock().unwrap();
        while c.busy {
            c = self.shared.cv.wait(c).unwrap();
        }
    }

    /// The scene and inputs, after the running frame (if any) finished.
    pub fn with<R>(&self, f: impl FnOnce(&mut Frame) -> R) -> R {
        self.wait();
        f(&mut self.shared.frame.lock().unwrap())
    }

    /// Starts a frame on the driver thread and returns at once; without a
    /// driver thread the frame runs here.
    pub fn begin(&self) {
        self.wait();
        if self.driver.is_none() {
            self.shared.frame.lock().unwrap().run();
            return;
        }
        {
            let mut c = self.shared.ctl.lock().unwrap();
            c.busy = true;
            c.go = true;
        }
        self.shared.cv.notify_all();
    }
}

impl Drop for Runtime {
    fn drop(&mut self) {
        self.wait();
        self.shared.ctl.lock().unwrap().quit = true;
        self.shared.cv.notify_all();
        if let Some(d) = self.driver.take() {
            let _ = d.join();
        }
    }
}
