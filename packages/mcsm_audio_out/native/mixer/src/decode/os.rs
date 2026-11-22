//! Thread roles: what each system is asked so a decode thread runs with the
//! threads that feed the device or below the frame's. `calls` is the
//! mapping, pure and tested on every platform; `apply` makes the calls. The
//! same roles as mcsm_jobs' thread_roles.dart.

/// A decode thread's role.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Role {
    /// Feeds what is heard next (the stream feeder: a chunk decoded late is
    /// heard as silence): macOS's user-interactive class.
    Feeder,
    /// Work no frame waits on yet (the decode cache's preloads): macOS's
    /// utility class.
    Background,
}

/// The systems with a mapping.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Os {
    Mac,
    Windows,
    Linux,
    Other,
}

/// What Linux lets a thread do with its nice: the process's nice (the
/// thread group leader's), the calling thread's, and RLIMIT_NICE's soft
/// limit (an unprivileged thread may lower its nice only down to
/// 20 - limit).
#[derive(Clone, Copy, PartialEq, Eq, Debug, Default)]
pub struct Nice {
    pub process: i32,
    pub thread: i32,
    pub rlimit: u64,
}

/// One system call.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Call {
    /// macOS `pthread_set_qos_class_self_np(class, 0)`.
    MacQos(u32),
    /// Windows `SetThreadPriority(GetCurrentThread(), priority)`.
    WinPriority(i32),
    /// Windows `SetThreadInformation(ThreadPowerThrottling)`, the execution
    /// speed bit: true EcoQoS (efficiency cores, a lower clock), false opted
    /// out.
    WinEcoQos(bool),
    /// Linux `setpriority(PRIO_PROCESS, 0, nice)`: the calling thread's
    /// nice (per thread on Linux).
    LinuxNice(i32),
}

const QOS_CLASS_USER_INTERACTIVE: u32 = 0x21;
const QOS_CLASS_UTILITY: u32 = 0x11;
const THREAD_PRIORITY_HIGHEST: i32 = 2;
const THREAD_PRIORITY_BELOW_NORMAL: i32 = -1;
/// Linux: the feeder's step above the process's nice where RLIMIT_NICE
/// allows it (the engine's raster thread on Android is at -5), and
/// background work's below it (`nice`'s own default step).
const FEEDER_STEP: i32 = 5;
const BACKGROUND_STEP: i32 = 10;

/// The calls that give a thread `role` on `os`. Windows: the feeder at the
/// highest normal priority, background work below normal (as the engine's
/// background threads), with EcoQoS off and on (Windows 11 puts EcoQoS
/// threads on the efficiency cores, as macOS does utility ones); not
/// background mode, whose very low I/O priority would stall a decode the
/// mixer waits on. Linux: the threads are the mixer's own and never serve
/// other work, so a nice raised for good is fine; a feeder goes above the
/// process only where RLIMIT_NICE allows, and never down.
pub fn calls(os: Os, role: Role, nice: Nice) -> [Option<Call>; 2] {
    match (os, role) {
        (Os::Mac, Role::Feeder) => [Some(Call::MacQos(QOS_CLASS_USER_INTERACTIVE)), None],
        (Os::Mac, Role::Background) => [Some(Call::MacQos(QOS_CLASS_UTILITY)), None],
        (Os::Windows, Role::Feeder) => [
            Some(Call::WinPriority(THREAD_PRIORITY_HIGHEST)),
            Some(Call::WinEcoQos(false)),
        ],
        (Os::Windows, Role::Background) => [
            Some(Call::WinPriority(THREAD_PRIORITY_BELOW_NORMAL)),
            Some(Call::WinEcoQos(true)),
        ],
        (Os::Linux, Role::Feeder) => {
            let lowest = 20 - nice.rlimit.min(40) as i32;
            let target = (nice.process - FEEDER_STEP).max(lowest);
            [
                (target < nice.thread).then_some(Call::LinuxNice(target)),
                None,
            ]
        }
        (Os::Linux, Role::Background) => {
            let target = (nice.process + BACKGROUND_STEP).min(19);
            [
                (target > nice.thread).then_some(Call::LinuxNice(target)),
                None,
            ]
        }
        (Os::Other, _) => [None, None],
    }
}

/// Gives the calling thread `role` (refused quietly where the system won't).
/// A thread otherwise takes the class of the thread that made it, here
/// whichever Dart thread first needed it.
pub fn take_role(role: Role) {
    for call in calls(this_os(), role, read_nice()).into_iter().flatten() {
        apply(call);
    }
}

fn this_os() -> Os {
    if cfg!(target_os = "macos") {
        Os::Mac
    } else if cfg!(windows) {
        Os::Windows
    } else if cfg!(any(target_os = "linux", target_os = "android")) {
        Os::Linux
    } else {
        Os::Other
    }
}

#[cfg(all(any(target_os = "linux", target_os = "android"), not(miri)))]
fn read_nice() -> Nice {
    let mut lim = libc::rlimit {
        rlim_cur: 0,
        rlim_max: 0,
    };
    // SAFETY: getrlimit writes one rlimit through a pointer to a live local.
    let ok = unsafe { libc::getrlimit(libc::RLIMIT_NICE, &mut lim) } == 0;
    // SAFETY: getpid and getpriority take and return plain integers; with
    // `who` 0 getpriority reads the calling thread, with the pid the thread
    // group's leader.
    let (process, thread) = unsafe {
        let pid = libc::getpid() as libc::id_t;
        (
            libc::getpriority(libc::PRIO_PROCESS, pid),
            libc::getpriority(libc::PRIO_PROCESS, 0),
        )
    };
    Nice {
        process,
        thread,
        // RLIM_INFINITY: any nice. rlim_t is narrower on 32-bit targets.
        #[allow(clippy::unnecessary_cast)]
        rlimit: if ok { lim.rlim_cur as u64 } else { 0 },
    }
}

#[cfg(not(all(any(target_os = "linux", target_os = "android"), not(miri))))]
fn read_nice() -> Nice {
    Nice::default()
}

#[cfg(miri)]
fn apply(_: Call) {}

#[cfg(not(miri))]
fn apply(call: Call) {
    match call {
        #[cfg(target_os = "macos")]
        Call::MacQos(class) => {
            extern "C" {
                fn pthread_set_qos_class_self_np(qos: u32, relative_priority: i32) -> i32;
            }
            // SAFETY: a plain system call about the calling thread; no pointers.
            unsafe { pthread_set_qos_class_self_np(class, 0) };
        }
        #[cfg(windows)]
        Call::WinPriority(p) => {
            use windows_sys::Win32::System::Threading::{GetCurrentThread, SetThreadPriority};
            // SAFETY: the calling thread's pseudo-handle and a priority; no
            // pointers.
            unsafe { SetThreadPriority(GetCurrentThread(), p) };
        }
        #[cfg(windows)]
        Call::WinEcoQos(on) => {
            use windows_sys::Win32::System::Threading::{
                GetCurrentThread, SetThreadInformation, ThreadPowerThrottling,
                THREAD_POWER_THROTTLING_CURRENT_VERSION, THREAD_POWER_THROTTLING_EXECUTION_SPEED,
                THREAD_POWER_THROTTLING_STATE,
            };
            let state = THREAD_POWER_THROTTLING_STATE {
                Version: THREAD_POWER_THROTTLING_CURRENT_VERSION,
                ControlMask: THREAD_POWER_THROTTLING_EXECUTION_SPEED,
                StateMask: if on {
                    THREAD_POWER_THROTTLING_EXECUTION_SPEED
                } else {
                    0
                },
            };
            // SAFETY: the struct is a live local of the size passed, read
            // only during the call. Refused before Windows 10 1709.
            unsafe {
                SetThreadInformation(
                    GetCurrentThread(),
                    ThreadPowerThrottling,
                    (&state as *const THREAD_POWER_THROTTLING_STATE).cast(),
                    std::mem::size_of::<THREAD_POWER_THROTTLING_STATE>() as u32,
                )
            };
        }
        #[cfg(any(target_os = "linux", target_os = "android"))]
        Call::LinuxNice(n) => {
            // SAFETY: plain integers; `who` 0 is the calling thread.
            unsafe { libc::setpriority(libc::PRIO_PROCESS, 0, n) };
        }
        _ => {}
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const NONE: Nice = Nice {
        process: 0,
        thread: 0,
        rlimit: 0,
    };

    #[test]
    fn macos_classes() {
        assert_eq!(
            calls(Os::Mac, Role::Feeder, NONE),
            [Some(Call::MacQos(0x21)), None]
        );
        assert_eq!(
            calls(Os::Mac, Role::Background, NONE),
            [Some(Call::MacQos(0x11)), None]
        );
    }

    #[test]
    fn windows_priority_and_ecoqos() {
        assert_eq!(
            calls(Os::Windows, Role::Feeder, NONE),
            [Some(Call::WinPriority(2)), Some(Call::WinEcoQos(false))]
        );
        assert_eq!(
            calls(Os::Windows, Role::Background, NONE),
            [Some(Call::WinPriority(-1)), Some(Call::WinEcoQos(true))]
        );
    }

    #[test]
    fn linux_background_steps_from_the_process() {
        assert_eq!(
            calls(Os::Linux, Role::Background, NONE)[0],
            Some(Call::LinuxNice(10))
        );
        let niced = Nice {
            process: 15,
            thread: 15,
            rlimit: 0,
        };
        assert_eq!(
            calls(Os::Linux, Role::Background, niced)[0],
            Some(Call::LinuxNice(19))
        );
        let already = Nice {
            process: 0,
            thread: 12,
            rlimit: 0,
        };
        assert_eq!(calls(Os::Linux, Role::Background, already), [None, None]);
    }

    #[test]
    fn linux_feeder_only_where_the_limit_allows() {
        assert_eq!(calls(Os::Linux, Role::Feeder, NONE), [None, None]);
        let some = Nice {
            process: 0,
            thread: 0,
            rlimit: 23,
        };
        assert_eq!(
            calls(Os::Linux, Role::Feeder, some)[0],
            Some(Call::LinuxNice(-3))
        );
        let any = Nice {
            process: 0,
            thread: 0,
            rlimit: u64::MAX,
        };
        assert_eq!(
            calls(Os::Linux, Role::Feeder, any)[0],
            Some(Call::LinuxNice(-5))
        );
        // Made by a lowered thread: back up as far as the limit allows.
        let made_low = Nice {
            process: 0,
            thread: 10,
            rlimit: 20,
        };
        assert_eq!(
            calls(Os::Linux, Role::Feeder, made_low)[0],
            Some(Call::LinuxNice(0))
        );
    }

    #[test]
    fn elsewhere_nothing() {
        assert_eq!(calls(Os::Other, Role::Feeder, NONE), [None, None]);
        assert_eq!(calls(Os::Other, Role::Background, NONE), [None, None]);
    }
}
