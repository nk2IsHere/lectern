//! Replays a session mcsm_audio's tool/native_parity.dart wrote through the
//! native mixer and compares the bits with the Dart engine's render (dev
//! only; the decoded PCM comes from the files the tool listed).
//!
//! usage: `cargo run --release --example parity -- <dir>`

use std::collections::HashMap;
use std::ffi::{c_char, c_void, CStr, CString};
use std::sync::Mutex;

use mcsm_mixer::source::CacheApi;
use mcsm_mixer::*;

struct Entry {
    data: Vec<f32>,
    channels: i32,
    rate: i32,
}

static PCM: Mutex<Option<HashMap<String, (String, i32, i32)>>> = Mutex::new(None);

unsafe extern "C" fn acquire(path: *const c_char) -> *mut c_void {
    let p = CStr::from_ptr(path).to_str().unwrap().to_string();
    let map = PCM.lock().unwrap();
    match map.as_ref().unwrap().get(&p) {
        None => std::ptr::null_mut(),
        Some((file, ch, rate)) => {
            let b = std::fs::read(file).unwrap();
            let data = b.chunks_exact(4).map(|c| f32::from_le_bytes(c.try_into().unwrap())).collect();
            Box::into_raw(Box::new(Entry { data, channels: *ch, rate: *rate })) as *mut c_void
        }
    }
}
unsafe extern "C" fn state(e: *mut c_void) -> i32 {
    if e.is_null() {
        -1
    } else {
        1
    }
}
unsafe extern "C" fn data(e: *mut c_void, frames: *mut i64, ch: *mut i32, rate: *mut i32) -> *mut f32 {
    let e = &mut *(e as *mut Entry);
    *ch = e.channels;
    *rate = e.rate;
    *frames = e.data.len() as i64 / e.channels as i64;
    e.data.as_mut_ptr()
}
unsafe extern "C" fn release(_e: *mut c_void) {}
unsafe extern "C" fn stream_open(_p: *const c_char, _h: f64) -> *mut c_void {
    std::ptr::null_mut()
}
unsafe extern "C" fn stream_ready(_s: *mut c_void) -> i32 {
    0
}
unsafe extern "C" fn stream_read(_s: *mut c_void, _o: *mut f32, _f: i64, _c: i64) -> i64 {
    0
}
unsafe extern "C" fn stream_missing(_s: *mut c_void) -> i64 {
    0
}
unsafe extern "C" fn stream_close(_s: *mut c_void) {}

fn main() {
    let dir = std::env::args().nth(1).expect("dir");
    let mut map = HashMap::new();
    for l in std::fs::read_to_string(format!("{dir}/pcm.tsv")).unwrap().lines() {
        let f: Vec<&str> = l.split('\t').collect();
        if f.len() == 4 {
            map.insert(f[0].to_string(), (f[1].to_string(), f[2].parse().unwrap(), f[3].parse().unwrap()));
        }
    }
    *PCM.lock().unwrap() = Some(map);
    let meta = std::fs::read_to_string(format!("{dir}/meta.txt")).unwrap();
    let mut it = meta.split_whitespace();
    let seed: i64 = it.next().unwrap().parse().unwrap();
    let total: i64 = it.next().unwrap().parse().unwrap();
    let blob = std::fs::read(format!("{dir}/model.bin")).unwrap();
    let api = CacheApi {
        acquire,
        state,
        wait: state,
        data,
        release,
        stream_open,
        stream_ready,
        stream_read,
        stream_take_missing: stream_missing,
        stream_close,
    };
    let t0 = std::time::Instant::now();
    let e = unsafe { mcsm_mix_create(blob.as_ptr(), blob.len() as i64, seed, 0, &api) };
    assert!(!e.is_null(), "bad blob");
    println!("model loaded in {} ms", t0.elapsed().as_millis());
    let script: Vec<Vec<String>> = std::fs::read_to_string(format!("{dir}/script.tsv"))
        .unwrap()
        .lines()
        .map(|l| l.split('\t').map(|s| s.to_string()).collect())
        .collect();
    let expected: Vec<f32> = std::fs::read(format!("{dir}/dart.f32"))
        .unwrap()
        .chunks_exact(4)
        .map(|c| f32::from_le_bytes(c.try_into().unwrap()))
        .collect();
    let mut out = vec![0f32; expected.len()];
    let mut next = 0;
    let mut pos = 0i64;
    let t1 = std::time::Instant::now();
    while pos < total {
        let n = (total - pos).min(1024);
        while next < script.len() {
            let f = &script[next];
            let at: i64 = f[0].parse().unwrap();
            if at >= pos + n + 100000 {
                break;
            }
            let name = CString::new(f[8].clone()).unwrap();
            let voice = CString::new(f[9].clone()).unwrap();
            let r = unsafe {
                mcsm_mix_post(
                    e,
                    f[1].parse().unwrap(),
                    f[2].parse().unwrap(),
                    at,
                    f[3].parse().unwrap(),
                    f[4].parse().unwrap(),
                    f[5].parse().unwrap(),
                    f[6].parse().unwrap(),
                    f[7].parse().unwrap(),
                    if f[8] == "-" { std::ptr::null() } else { name.as_ptr() },
                    if f[9] == "-" { std::ptr::null() } else { voice.as_ptr() },
                )
            };
            assert_eq!(r, 0, "ring full");
            next += 1;
        }
        unsafe { mcsm_mix_render(e, out[(pos * 2) as usize..].as_mut_ptr(), n) };
        pos += n;
    }
    println!("native render: {:.1} s in {} ms", total as f64 / 48000.0, t1.elapsed().as_millis());
    let mut first = None;
    let mut diffs = 0usize;
    let mut maxd = 0f32;
    for i in 0..expected.len() {
        if expected[i].to_bits() != out[i].to_bits() {
            diffs += 1;
            maxd = maxd.max((expected[i] - out[i]).abs());
            if first.is_none() {
                first = Some(i);
            }
        }
    }
    let mut buf = [0u8; 256];
    let mut problems = Vec::new();
    loop {
        let n = unsafe { mcsm_mix_problem(e, buf.as_mut_ptr(), 256) };
        if n == 0 {
            break;
        }
        problems.push(String::from_utf8_lossy(&buf[..n as usize]).into_owned());
    }
    problems.sort();
    std::fs::write(format!("{dir}/native_problems.txt"), problems.join("\n")).unwrap();
    std::fs::write(
        format!("{dir}/native.f32"),
        out.iter().flat_map(|v| v.to_le_bytes()).collect::<Vec<u8>>(),
    )
    .unwrap();
    let mut arena = [0i64; 2];
    unsafe { mcsm_mix_arena(e, arena.as_mut_ptr()) };
    unsafe { mcsm_mix_destroy(e) };
    match first {
        None => println!("IDENTICAL: {} samples; arena live {} B, overflow {}", expected.len(), arena[0], arena[1]),
        Some(i) => println!(
            "DIFFER: {diffs} samples, first at frame {} ({:.3} s), max |d| {maxd:e}",
            i / 2,
            (i / 2) as f64 / 48000.0
        ),
    }
}
