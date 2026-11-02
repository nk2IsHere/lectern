# mcsm8: Impeller Vulkan on the Windows and Linux embedders

Status: decided 2026-10-26; built and released as engine archive mcsm8 (patches 0013–0018); Vulkan is the default on Windows and Linux, GLES the fallback.
macOS stays on Metal.

## Decision

The desktop embedders ran Impeller only on GLES 3.0 (ANGLE on D3D11 on Windows, GL in the GTK embedder on Linux).
GLES 3.0 has no viewport arrays, storage buffers or compute, costs more per draw (ANGLE translation) and reads textures back as zeros, which limits S2 and later presentation work.
Decided 2026-10-26: run Impeller's Vulkan backend on both embedders through our patched engine, by default where a usable Vulkan device exists, with GLES kept as fallback and forced switch, and the backend logged (docs/memory/decisions.md).
- The missing piece was a Vulkan compositor in each embedder; Impeller's Vulkan backend and the embedder API's Vulkan surface already existed.
- Structural per-draw cuts only, no microsecond tuning.
- Linux, GTK3 has no Vulkan surface: render into exportable images that GTK's GL compositing draws, instead of presenting through a native child window or our own Wayland subsurface (GTK would not position, scale, clip or stack those, and resizes would need hand synchronisation).

## Current design

Patches in `third_party/flutter_engine/patches/` (details in its README):
- **0013, embedder Vulkan backing stores for Impeller:** the embedder's VkImage wrapped as the resolve target of a 4× MSAA layer with its own depth/stencil; the Impeller Vulkan surface stops acquiring swapchain images when a compositor is installed (both desktop embedders always install one).
- **0014, Linux:** our own loader, instance and device (Impeller's needs plus `multiViewport` and the vertex viewport index where present; the queue behind one mutex for every caller); `fl_compositor_vulkan` renders into exportable images that GTK's GL context imports without a CPU copy (`VK_KHR_external_memory_fd` / `GL_EXT_memory_object_fd`, ordered with external semaphores), else through a read-back.
- **0015, Windows:** Impeller on Vulkan in `FlutterWindowsEngine` unless forced off; `CompositorVulkan` presents through a swapchain per view on its HWND, keeping the GL path's resize handshake and DWM pacing; the GPU-preference adapter is matched by LUID; no `vulkan-1.dll`, no instance or device, or no device passing Impeller's checks → the ANGLE path, with the reason logged.
- **0016, Flutter GPU on Vulkan:** feature bits per backend; viewport arrays on Vulkan (pipelines built with N viewports, shaders write `gl_ViewportIndex` under `IMPELLER_TARGET_VULKAN`); a command buffer's passes encode as they go.
- **0017, correctness:** host-visible buffers that don't fit the staging pool's memory type are allocated outside it; render-pass cache fixes.
- **0018, CPU cost:** cheaper binding replays and submits, which had made Vulkan's CPU side slower than GLES's.
- MRT, instancing and first-instance draws work on Vulkan without new code; compute exists in Impeller Vulkan but Flutter GPU doesn't expose it (left for S2).
- Shader bundles carry SPIR-V next to GLSL ES on Linux and Windows (asset dir `opengl_es_vulkan`).
- A disk pipeline cache directory is given to Impeller on desktop Vulkan.

Backend choice and logging:
- `MCSM_RENDERER=gles|vulkan` forces a backend (`--renderer=` maps to it); on Linux `FLUTTER_LINUX_RENDERER=opengl|software` still works.
- The engine logs `renderer: Vulkan <device> (…)` or `renderer: ANGLE/GLES (…)`; the player logs `renderer: vulkan|gles|metal, engine features N`.

Verified:
- gpu_smoke's checks pass on Vulkan; the validation layer is clean (gpu_smoke, treehouse real time, the Ep101 routes).
- Treehouse D1 events and audio are bit-identical across Vulkan, GLES and Mac; Vulkan vs GLES frames differ only by GPU rounding (compare every frame, not one).
- Tested on a Linux NVIDIA GPU and on an Intel UHD 620 Windows machine; the Windows VMs (software rendering only) build and check function.

Out of scope: compute in Flutter GPU, HDR swapchains, Vulkan external textures for plugins, mobile.

## Links

- docs/areas/engine.md (the patched engine, renderers per OS, fetch and build)
- docs/areas/perf.md
- `third_party/flutter_engine/README.md`
