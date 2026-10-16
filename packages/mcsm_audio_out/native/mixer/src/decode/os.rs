//! Thread priorities.

/// Moves the calling thread below the UI, raster and audio threads, so
/// background decodes never compete with a frame: on macOS the utility QoS
/// class (Apple's scheduler places threads by QoS, not by priority), on
/// other systems the lowest priority through `thread-priority`.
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
    #[cfg(all(not(target_os = "macos"), not(miri)))]
    {
        let _ = thread_priority::set_current_thread_priority(thread_priority::ThreadPriority::Min);
    }
}
