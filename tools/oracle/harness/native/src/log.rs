//! The harness's own log, `<dir>/harness.log`, and the working directory
//! (`MCSM_HARNESS_DIR`, default `C:\mcsm\oracle\harness`) where captures and
//! event logs go unless a command names another place.

use std::fs::{self, File, OpenOptions};
use std::io::Write;
use std::path::PathBuf;
use std::sync::{Mutex, OnceLock};
use std::time::{SystemTime, UNIX_EPOCH};

static FILE: Mutex<Option<File>> = Mutex::new(None);
static DIR: OnceLock<PathBuf> = OnceLock::new();

pub fn dir() -> &'static PathBuf {
    DIR.get_or_init(|| {
        let d = std::env::var_os("MCSM_HARNESS_DIR")
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from(r"C:\mcsm\oracle\harness"));
        let _ = fs::create_dir_all(&d);
        d
    })
}

pub fn init() {
    let path = dir().join("harness.log");
    if let Ok(f) = OpenOptions::new().create(true).append(true).open(path) {
        *FILE.lock().unwrap_or_else(|e| e.into_inner()) = Some(f);
    }
}

pub fn line(s: &str) {
    let t = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0);
    if let Some(f) = FILE.lock().unwrap_or_else(|e| e.into_inner()).as_mut() {
        let _ = writeln!(f, "{t:.3} {s}");
        let _ = f.flush();
    }
}
