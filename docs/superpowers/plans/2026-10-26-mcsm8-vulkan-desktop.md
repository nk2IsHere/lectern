# mcsm8 plan: Impeller Vulkan on Windows and Linux

Spec: `docs/superpowers/specs/2026-10-26-mcsm8-vulkan-desktop-design.md`. Engine work on `$MCSM_DATA/engine/flutter` branch `mcsm-engine7` (new commits after 0012, exported as patches 0013+); repo work on `fix-engine7`. Linux builds on the workstation (incremental engine builds take minutes), Windows builds in VM 2, Windows GPU runs on the tablet (`home-wintablet`, UHD 620, Vulkan 1.3). Results are written into this file as tasks finish.

The order differs from the spec's in one place: Linux comes before Windows, because a Linux engine rebuild takes a minute or two and the RTX is the fastest loop for proving V1 and the Flutter GPU checks. Windows follows on the same embedder groundwork.

## Tasks

1. **Probes.**
   - [x] Tablet: `vulkaninfo` shows instance 1.3.204 and a UHD 620 device at api 1.3.215, with `multiViewport`, `shaderOutputViewportIndex`, `VK_EXT_shader_viewport_index_layer`, 16 viewports and 8 colour attachments.
   - [ ] RTX: the NVIDIA ICD and lavapipe are installed on the host (`/usr/share/vulkan/icd.d`). Features come from our own engine's log, since the host has no `vulkaninfo`.
   - [ ] VM: a software ICD for functional checks (lavapipe from mesa-dist-win, or SwiftShader from the engine's `third_party/swiftshader`).
   - [x] Shader bundles: Linux and Windows bundles already carry `vulkan` (SPIR-V) next to `opengl_es`. flutter_scene keeps both for those OSes (asset dir `opengl_es_vulkan`), so V7 needs at most a check of mcsm_look_scene's hook.
2. **V1 embedder (patch 0013):**
   - an Impeller `kFlutterBackingStoreTypeVulkan` render target (VkImage wrapped as a texture source, MSAA + depth/stencil transients, layout handling);
   - `render_to_surface=false` with a compositor;
   - a unit-test-free proof through the Linux compositor (task 3).
3. **V3a Linux compositor, copy path (patch 0015, part 1):**
   - `kVulkan` in `fl_engine` behind `MCSM_RENDERER` / `FLUTTER_LINUX_RENDERER=vulkan`;
   - our own instance and device (the loader through `dlopen("libvulkan.so.1")`, a queue mutex);
   - `FlCompositorVulkan` with device-local backing stores, layers composited into one image, a copy to a host-visible buffer, and the existing GL upload/draw in `render`;
   - the renderer line in the log.
   - Check: gpu_smoke on Vulkan on the RTX (headless GNOME Shell), then the player's D1 capture.
4. **V3b Linux external memory (patch 0015, part 2):**
   - export with `VK_KHR_external_memory_fd` and import with `GL_EXT_memory_object_fd` in GDK's context;
   - semaphores with `VK_KHR_external_semaphore_fd` + `GL_EXT_semaphore_fd`, or a fence wait;
   - fall back to 3's copy.
   - Check: the same captures, and frame time vs the copy.
5. **V2 Windows (patch 0014):**
   - Vulkan setup in `FlutterWindowsEngine` (`vulkan-1.dll`, LUID match, features, queue mutex);
   - `CompositorVulkan` with a swapchain per view (resize handshake, present mode by `NeedsVsync`);
   - fallback to ANGLE, and the renderer line.
   - Check: gpu_smoke and D1 on the tablet (Vulkan and GLES), and functional runs in the VM on the software ICD.
6. **V5 viewport arrays + V4 cuts + V8 cache (patch 0016, flutter_scene P35):**
   - multiViewport + viewport index features on the device;
   - `RenderPassVK::McsmSetViewports` and pipelines with N viewports;
   - the SPIR-V rewrite of `mcsm_viewport_index` into `BuiltIn ViewportIndex`;
   - per-backend feature bits;
   - skip same-pipeline binds and reuse unchanged descriptor sets;
   - several passes per command buffer;
   - `cache_directory` + persistence.
   - Check: gpu_smoke tiles (0 px) on the RTX and the tablet, and one measurement.
7. **Players on Vulkan, release:**
   - runners and play scripts pass the renderer switch;
   - captures Vulkan vs GLES on the RTX and the tablet (events/audio identical, pixel statistics);
   - Mac captures byte-identical;
   - six targets, archives `data/engine-mcsm8/`, docs (status-players-linux-windows, engine README, status-perf).
