---
name: reference-windows-tablet
description: A Windows x64 laptop-class machine with an Intel UHD 620 iGPU runs real-GPU Windows checks (Vulkan/GLES); treat it like a VM (install tools freely), unattended runs only; connection details are in private config
type: reference
---

- **What it is:** a freshly installed Windows 10 LTSC machine with a 4-core U-series CPU and an Intel UHD 620 (Vulkan 1.1 ICD). It is the real-GPU Windows test machine ([[decision-vulkan-desktop]]) and a possible real-GPU exe oracle (WARP in the VMs draws no character shadows: [[reference-exe-oracle]]).
- **How scripts reach it:** `MCSM_TABLET_HOST` (its ssh alias) from the environment or the private config (`private/config/*.env`). Account, hostname, driver versions and setup notes are in `private/machines/tablet.md`.
- **Rules:** treat it like the VMs: install what the work needs and note it in your notes; work under `C:\mcsm\`. Someone is logged in at the console: GUI runs go through a scheduled task in the interactive session, unattended (never take the pointer, focus or Space), and stop only your own PIDs. Heavy Windows builds stay in the build VM. A game copy there is local and never leaves the machine.
