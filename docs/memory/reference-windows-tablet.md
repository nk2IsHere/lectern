---
name: reference-windows-tablet
description: The user's real-GPU Windows test machine — ssh home-wintablet (fresh Windows 10 IoT LTSC 21H2, i5-8365U, Intel UHD 620, 16 GB); treat it like a VM (install tools freely); Vulkan/GLES runs on real Intel graphics, a possible real-GPU exe oracle
type: reference
---

User, 2026-10-26: "you can ssh home-wintablet now" (the machine offered for Windows Vulkan testing in [[decision-vulkan-desktop]]).

- **Access:** `ssh -o BatchMode=yes home-wintablet` from the Mac (key auth; PowerShell 5.1 is the shell; it warns about the missing post-quantum key exchange, which is harmless). Account `desktop-r4ouqr4\nik`.
- **Machine (surveyed 2026-10-26):** Windows 10 IoT Enterprise LTSC 10.0.19044, x64; Intel Core i5-8365U; 15.3 GB RAM; Intel UHD Graphics 620 (Gen9.5), driver 31.0.101.2140 (2025-11-05; updated 2026-10-26 from .2135), `vulkan-1.dll` present, Intel ICD `igvk64.json` api_version 1.1; 3000×2000 panel; C: ~442 GB free. git, cargo and the Vulkan SDK are not installed (only the Store python stub).
- **The user is logged in at the console** and uses it. GUI runs need that interactive session (a scheduled task with `/it`, as in the VMs), must be unattended (never take the pointer, focus or Space), and stop only their own PIDs.

User, 2026-10-26: "you're allowed to treat this tablet as a vm - install tools and so on, it is a freshly installed windows system".

**How to apply:** treat it like the workstation VMs. Install what the work needs (Vulkan SDK/vulkaninfo, git, Rust, VS Build Tools, the Flutter toolchain…) and note the installs in the agent's notes; work under `C:\mcsm\`. Heavy Windows builds are still faster in the VMs (12 cores vs a 4-core U-series chip), so build there unless a real-GPU build/debug loop needs to be local. It is the first real Windows GPU we have, so it can host a real-GPU exe oracle (WARP draws no character shadows: [[reference-exe-oracle]]); a game copy there follows the VM rule: a local copy that never leaves the machine and never goes into git. The unattended-run rule stays (the console session is logged in).
