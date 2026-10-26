---
name: decision-vulkan-desktop
description: Windows and Linux move from Impeller's GLES backend (ANGLE/D3D11 on Windows, GL on Linux) to its Vulkan backend through our patched engine; mcsm7 ships first with GLES falling back to one draw per tile, Vulkan comes as mcsm8 from the engine agent
type: project
---

User, 2026-10-26, on learning the desktop embedders only run Impeller on GLES 3.0 (Windows: ANGLE on D3D11; Linux: the GTK embedder, GL only): "if we are editing engine a lot, time to use this subagent in full. lets do vulkan".

**Why:** GLES 3.0 is too limited for S2 and the later presentation upgrades. It has no viewport arrays, no storage buffers and no compute (Impeller's GLES backend has no compute pass), costs more per draw (ANGLE translation on Windows), and texture readback gives zeros. Impeller's Vulkan backend is complete (Android's default), and the engine already has the embedder API's Vulkan surface (`shell/platform/embedder/embedder_surface_vulkan_impeller.cc`) and a KHR swapchain. The missing piece is a Vulkan compositor in `shell/platform/windows` and `shell/platform/linux`, which today have only `compositor_opengl` / `fl_compositor_opengl` and software.

**How to apply:**
- mcsm7 isn't held for Vulkan. On GLES, shadow casters keep one draw per tile (no viewport-array emulation on GLES). Viewport arrays, the instanced draw API, per-instance data and MRT stay on Metal.
- mcsm8 (the engine agent, right after mcsm7) brings Vulkan to both embedders: Windows (Win32 surface, swapchain), Linux GTK (direct present, or a dma-buf export into GTK's GL compositing), 0009–0011's cuts ported where they apply, viewport arrays (multiViewport) / MRT / instancing checks in gpu_smoke on Vulkan, and SPIR-V bundles next to GLSL ES. Vulkan is the default where it works; GLES stays as the fallback and as a forced switch, and the backend in use is logged. A spec goes in docs/superpowers/specs first.
- Testing: Linux on the workstation's RTX 4060 Ti. Windows on the user's tablet (Intel UHD 620, [[reference-windows-tablet]]). GPU passthrough to a workstation VM was recommended against (2026-10-26): the 4060 Ti is the workstation's only GPU (the Ryzen 5800X has none built in) and drives the user's GNOME desktop and the Linux GPU runs; the VMs run under rootless Docker. The VMs (WARP only) keep doing the Windows builds; a software Vulkan driver there is for functional checks only.
- No chasing microseconds ([[feedback-perf-focus]]). macOS stays on Metal. Related: [[status-perf]], [[status-players-linux-windows]], [[decision-desktop-first]].
