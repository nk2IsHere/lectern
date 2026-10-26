---
name: reference-windows-tablet
description: The user's real-GPU Windows test machine — ssh home-wintablet (Windows 10 IoT LTSC 21H2, i5-8365U, Intel UHD 620, 16 GB); for Vulkan/GLES runs of the engine and players on real Intel graphics, not for builds
type: reference
---

User, 2026-10-26: "you can ssh home-wintablet now" (the machine offered for Windows Vulkan testing in [[decision-vulkan-desktop]]).

- **Access:** `ssh -o BatchMode=yes home-wintablet` from the Mac (key auth; PowerShell 5.1 is the shell; it warns about the missing post-quantum key exchange, which is harmless). Account `desktop-r4ouqr4\nik`.
- **Machine (surveyed 2026-10-26):** Windows 10 IoT Enterprise LTSC 10.0.19044, x64; Intel Core i5-8365U; 15.3 GB RAM; Intel UHD Graphics 620 (Gen9.5), driver 31.0.101.2135 (2025-03-06), `vulkan-1.dll` present, Intel ICD `igvk64.json` api_version 1.1; 3000×2000 panel; C: ~442 GB free. git, cargo and the Vulkan SDK are not installed (only the Store python stub).
- **The user is logged in at the console** and uses it. GUI runs need that interactive session (a scheduled task with `/it`, as in the VMs), must be unattended (never take the pointer, focus or Space), and stop only their own PIDs.

**How to apply:** Windows builds stay in the workstation VMs; copy the built engine/player/gpu_smoke over and run them here. Keep everything under `C:\mcsm\`, install as little as possible, and note anything installed in the agent's notes. It is also the first real Windows GPU we have, so it could later host a real-GPU exe oracle (WARP draws no character shadows: [[reference-exe-oracle]]); ask the user before copying the game there.
