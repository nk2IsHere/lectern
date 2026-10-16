//! The output device (spec R5): the system's default output through `cpal`
//! (CoreAudio on macOS, WASAPI on Windows, ALSA on Linux), 48 kHz float32
//! stereo, rendering inside its callback.
//!
//! The device owns what renders ([Render]) while it runs; the stream's
//! callback is the only place that reaches it.

use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{BufferSize, StreamConfig, SupportedBufferSize};

/// What fills the device's buffers, on the device's thread.
pub trait Render: Send + 'static {
    /// Fills [out] with interleaved stereo frames.
    fn render(&mut self, out: &mut [f32]);
}

/// Why the device didn't start: the code `mcsm_mix_start` returns and the
/// platform's message.
pub struct StartError {
    pub code: i32,
    pub message: String,
}

fn fail(code: i32, message: impl std::fmt::Display) -> StartError {
    StartError { code, message: message.to_string() }
}

pub struct Device {
    /// Plays while it lives; dropping it stops the callback and frees the
    /// renderer.
    _stream: cpal::Stream,
}

impl Device {
    /// Starts the default output with [render], asking for [period]-frame
    /// buffers (FMOD's default, and what soloud used) when the device
    /// allows it.
    pub fn start<R: Render>(mut render: Box<R>, period: u32) -> Result<Device, StartError> {
        let host = cpal::default_host();
        let device = host.default_output_device().ok_or_else(|| fail(-1, "no default output device"))?;
        // The buffer as asked when the device's range holds it; else the
        // device's own (the render takes any length).
        let fits = device.supported_output_configs().is_ok_and(|mut cs| {
            cs.any(|c| {
                c.channels() == 2
                    && matches!(c.buffer_size(), SupportedBufferSize::Range { min, max } if (*min..=*max).contains(&period))
            })
        });
        let config = StreamConfig {
            channels: 2,
            sample_rate: 48000,
            buffer_size: if fits { BufferSize::Fixed(period) } else { BufferSize::Default },
        };
        let stream = device
            .build_output_stream::<f32, _, _>(
                config,
                move |out: &mut [f32], _| render.render(out),
                // A device lost while playing: silence until the engine is
                // made again (nothing to recover from on this thread).
                |_| {},
                None,
            )
            .map_err(|e| fail(-5, e))?;
        stream.play().map_err(|e| fail(-6, e))?;
        Ok(Device { _stream: stream })
    }
}
