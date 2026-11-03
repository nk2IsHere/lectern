//! The per-frame Enlighten update as the S2 session runs it
//! (formats/s2/enlighten.md "Where it runs"): the main thread gathers the
//! scene's lights at its render build and hands them over; the jobs then run
//! off that thread (here a driver thread that runs every system's input job,
//! then every solve and bounce, on the scene's worker pool) while the main
//! thread goes on. The caller waits for a frame only when it next needs the
//! outputs or hands over new inputs; outputs are double-buffered, so frame
//! n's texture stays readable while frame n + 1 solves.
use crate::input::{falloff_table, Light, LitLight, Materials};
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
    /// comes from `GEVS` each frame, as the update computes it; spot and
    /// point shadows (the GPU duster pass) are not modelled yet.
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
    pub albedo: Vec<Vec<u8>>,
    pub emissive: Vec<Vec<u8>>,
}

impl Frame {
    pub fn new(scene: Scene) -> Frame {
        let n = scene.data.systems.len();
        // Defaults as RenderEnlightenSystem's constructor leaves them (the
        // oracle's buffers): albedo 0xba per channel with alpha 0xff,
        // emissive 0.
        let albedo = scene
            .data
            .systems
            .iter()
            .map(|s| [0xba, 0xba, 0xba, 0xff].repeat(s.iw.clusters()))
            .collect();
        let emissive = scene
            .data
            .systems
            .iter()
            .map(|s| vec![0u8; 8 * s.iw.clusters()])
            .collect();
        Frame {
            scene,
            handed: Vec::new(),
            changed: true,
            lights: Vec::new(),
            shadowed: Vec::new(),
            vis: vec![Vec::new(); n],
            vis_cache: (0..n).map(|_| VisCache::default()).collect(),
            albedo,
            emissive,
        }
    }

    pub fn set_lights(&mut self, ls: &[EnlLight]) {
        let same = ls.len() == self.handed.len()
            && ls.iter().zip(&self.handed).all(|(l, h)| l.bits() == *h);
        if same {
            return;
        }
        self.changed = true;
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

    /// One frame of every system (visibility, input lighting, solve,
    /// bounce).
    pub fn run(&mut self) {
        let n = self.scene.data.systems.len();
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
                        vis: self.shadowed[j].then(|| self.vis[i][j].as_slice()),
                    })
                    .collect(),
                materials: Materials {
                    albedo: &self.albedo[i],
                    emissive: &self.emissive[i],
                },
            })
            .collect();
        self.scene.frame(&frames);
        self.changed = false;
    }

    /// Restores a saved state (Scene::save_state); the next frame
    /// recomputes the visibility and incident lighting from its lights.
    pub fn load_state(&mut self, b: &[u8]) -> bool {
        let ok = self.scene.load_state(b);
        if ok {
            self.changed = true;
        }
        ok
    }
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
        let s = SliceScene::load(dir)?;
        Ok(Runtime::new(Scene::with_threads(s.data, s.dirs, threads)))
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
