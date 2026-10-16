//! The output device (spec R5): CoreAudio's default output unit, 48 kHz
//! float32 stereo, rendering inside its IO callback. Other platforms add a
//! backend here (WASAPI, ALSA); until then they have no real-time output.

use std::ffi::c_void;

/// Renders [frames] interleaved stereo frames into [out].
pub type RenderFn = unsafe fn(ctx: *const c_void, out: &mut [f32]);

#[cfg(target_os = "macos")]
mod mac {
    use super::RenderFn;
    use std::ffi::c_void;

    #[repr(C)]
    struct ComponentDescription {
        kind: u32,
        sub: u32,
        maker: u32,
        flags: u32,
        mask: u32,
    }

    #[repr(C)]
    struct StreamDescription {
        rate: f64,
        format: u32,
        flags: u32,
        bytes_per_packet: u32,
        frames_per_packet: u32,
        bytes_per_frame: u32,
        channels: u32,
        bits: u32,
        reserved: u32,
    }

    #[repr(C)]
    struct Buffer {
        channels: u32,
        bytes: u32,
        data: *mut c_void,
    }

    #[repr(C)]
    struct BufferList {
        n: u32,
        buffers: [Buffer; 1],
    }

    type Callback = unsafe extern "C" fn(*mut c_void, *mut u32, *const c_void, u32, u32, *mut BufferList) -> i32;

    #[repr(C)]
    struct CallbackStruct {
        proc_: Callback,
        refcon: *mut c_void,
    }

    #[link(name = "AudioToolbox", kind = "framework")]
    extern "C" {
        fn AudioComponentFindNext(after: *mut c_void, desc: *const ComponentDescription) -> *mut c_void;
        fn AudioComponentInstanceNew(comp: *mut c_void, out: *mut *mut c_void) -> i32;
        fn AudioComponentInstanceDispose(unit: *mut c_void) -> i32;
        fn AudioUnitSetProperty(unit: *mut c_void, id: u32, scope: u32, element: u32, data: *const c_void, size: u32) -> i32;
        fn AudioUnitInitialize(unit: *mut c_void) -> i32;
        fn AudioUnitUninitialize(unit: *mut c_void) -> i32;
        fn AudioOutputUnitStart(unit: *mut c_void) -> i32;
        fn AudioOutputUnitStop(unit: *mut c_void) -> i32;
    }

    const OUTPUT: u32 = 0x61756f75; // 'auou'
    const DEFAULT_OUTPUT: u32 = 0x64656620; // 'def '
    const APPLE: u32 = 0x6170706c; // 'appl'
    const STREAM_FORMAT: u32 = 8;
    const SET_RENDER_CALLBACK: u32 = 23;
    const BUFFER_FRAME_SIZE: u32 = 0x6673697a; // 'fsiz'
    const SCOPE_GLOBAL: u32 = 0;
    const SCOPE_INPUT: u32 = 1;
    const LPCM: u32 = 0x6c70636d; // 'lpcm'
    const FLOAT_PACKED: u32 = 1 | 8;

    pub struct Device {
        unit: *mut c_void,
        _ctx: Box<(RenderFn, *const c_void)>,
    }

    unsafe impl Send for Device {}

    unsafe extern "C" fn callback(
        refcon: *mut c_void,
        _flags: *mut u32,
        _time: *const c_void,
        _bus: u32,
        frames: u32,
        list: *mut BufferList,
    ) -> i32 {
        let ctx = &*(refcon as *const (RenderFn, *const c_void));
        let b = &(*list).buffers[0];
        let n = (frames as usize * 2).min(b.bytes as usize / 4);
        let out = std::slice::from_raw_parts_mut(b.data as *mut f32, n);
        (ctx.0)(ctx.1, out);
        0
    }

    impl Device {
        pub fn start(render: RenderFn, ctx: *const c_void, period: u32) -> Result<Device, i32> {
            unsafe {
                let desc = ComponentDescription { kind: OUTPUT, sub: DEFAULT_OUTPUT, maker: APPLE, flags: 0, mask: 0 };
                let comp = AudioComponentFindNext(std::ptr::null_mut(), &desc);
                if comp.is_null() {
                    return Err(-1);
                }
                let mut unit = std::ptr::null_mut();
                let e = AudioComponentInstanceNew(comp, &mut unit);
                if e != 0 {
                    return Err(e);
                }
                let fmt = StreamDescription {
                    rate: 48000.0,
                    format: LPCM,
                    flags: FLOAT_PACKED,
                    bytes_per_packet: 8,
                    frames_per_packet: 1,
                    bytes_per_frame: 8,
                    channels: 2,
                    bits: 32,
                    reserved: 0,
                };
                let size = std::mem::size_of::<StreamDescription>() as u32;
                let e = AudioUnitSetProperty(unit, STREAM_FORMAT, SCOPE_INPUT, 0, &fmt as *const _ as *const c_void, size);
                if e != 0 {
                    AudioComponentInstanceDispose(unit);
                    return Err(e);
                }
                // The device's buffer as FMOD's default (and soloud's) left it:
                // best effort.
                let _ = AudioUnitSetProperty(unit, BUFFER_FRAME_SIZE, SCOPE_GLOBAL, 0, &period as *const u32 as *const c_void, 4);
                let ctx_box = Box::new((render, ctx));
                let cb = CallbackStruct { proc_: callback, refcon: &*ctx_box as *const _ as *mut c_void };
                let e = AudioUnitSetProperty(
                    unit,
                    SET_RENDER_CALLBACK,
                    SCOPE_INPUT,
                    0,
                    &cb as *const _ as *const c_void,
                    std::mem::size_of::<CallbackStruct>() as u32,
                );
                if e != 0 {
                    AudioComponentInstanceDispose(unit);
                    return Err(e);
                }
                let e = AudioUnitInitialize(unit);
                if e != 0 {
                    AudioComponentInstanceDispose(unit);
                    return Err(e);
                }
                let e = AudioOutputUnitStart(unit);
                if e != 0 {
                    AudioUnitUninitialize(unit);
                    AudioComponentInstanceDispose(unit);
                    return Err(e);
                }
                Ok(Device { unit, _ctx: ctx_box })
            }
        }
    }

    impl Drop for Device {
        fn drop(&mut self) {
            unsafe {
                AudioOutputUnitStop(self.unit);
                AudioUnitUninitialize(self.unit);
                AudioComponentInstanceDispose(self.unit);
            }
        }
    }
}

#[cfg(target_os = "macos")]
pub use mac::Device;

#[cfg(not(target_os = "macos"))]
pub struct Device;

#[cfg(not(target_os = "macos"))]
impl Device {
    pub fn start(_render: RenderFn, _ctx: *const c_void, _period: u32) -> Result<Device, i32> {
        Err(-2)
    }
}
