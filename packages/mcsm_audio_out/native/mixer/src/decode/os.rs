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

/// Moves the calling thread up with the threads that feed the audio device
/// (the stream feeder: a chunk decoded late is heard as silence): on macOS
/// the user-interactive QoS class, elsewhere the highest priority
/// `thread-priority` may set (refused quietly where the system won't). A
/// thread otherwise takes the class of the thread that made it, here
/// whichever Dart thread first opened a stream.
pub fn raise_priority() {
    #[cfg(all(target_os = "macos", not(miri)))]
    {
        extern "C" {
            fn pthread_set_qos_class_self_np(qos: u32, relative_priority: i32) -> i32;
        }
        const QOS_CLASS_USER_INTERACTIVE: u32 = 0x21;
        // SAFETY: a plain system call about the calling thread; no pointers.
        unsafe { pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0) };
    }
    #[cfg(all(not(target_os = "macos"), not(miri)))]
    {
        let _ = thread_priority::set_current_thread_priority(thread_priority::ThreadPriority::Max);
    }
}
