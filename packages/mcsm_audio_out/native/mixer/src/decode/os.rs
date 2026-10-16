//! Thread priorities (the platform's calls).

/// Moves the calling thread below the UI, raster and audio threads (macOS:
/// the utility QoS class), so background decodes never compete with a frame.
pub fn lower_priority() {
    #[cfg(all(target_os = "macos", not(miri)))]
    {
        extern "C" {
            fn pthread_set_qos_class_self_np(qos: u32, relative_priority: i32) -> i32;
        }
        const QOS_CLASS_UTILITY: u32 = 0x11;
        // SAFETY: a plain system call about the calling thread; no pointers.
        unsafe { pthread_set_qos_class_self_np(QOS_CLASS_UTILITY, 0) };
    }
}
