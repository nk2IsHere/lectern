# Visual frame: world axes, cameras, projection and depth

This file covers the coordinate frame of S1's meshes, skeletons and agents, how a camera agent becomes a projection, its clip planes and the depth buffer.
Meshes are in [meshes](meshes.md), animation in [animation](animation.md), the screen's shape in [post](post.md) "Render area".

## World frame [LOCAL]

- The Telltale world frame is right-handed, with +Y up, and characters face +Z.
  The UV triple-product sign is −1 on 375 of 400 sampled character and UI text meshes, and Jesse's left leg sits at +x while he faces +z.
- This is the glTF frame, so meshes, skeletons and clips converted to glTF keep Telltale coordinates as they are.

## Mapping to the `.fscene` frame [LOCAL]

- Our `.fscene` scene documents are left-handed.
- A Telltale node transform maps to `.fscene` with `T.z → −T.z` and `Q → (−x, −y, z, w)`.
- This is the conversion that S1's cook (`tools/mcsm`'s `cook_geometry.dart`, through `mcsm_look`'s `fscene_vertices.dart`) applies to glTF content (`F = diag(1, 1, −1)`), so mirrored agent transforms and cooked meshes agree.
- The slice's scene layout is in [slice](../../port/slice.md).

## Cameras [EXE 0x5f4320, 0x672740, 0x489720]

- A camera looks along its local +Z in the Telltale frame, the same as characters, which is local −Z in the mirrored `.fscene` frame.
- A camera's up is its local +Y.
- A camera agent's `Field of View` × `Field of View Scale` (degrees) is applied as a vertical angle of FoV · scale · π/240 rad, that is 0.75 × the angle in degrees.
  [FOOTAGE 70 mm lens shot: 25.75° measured against 25.76° predicted]
- The aspect is the camera's `Aspect Ratio` if it is > 0, else the viewport's.
- The viewport is the screen (see [post](post.md) "Render area"): 16:9 in episodes, with pillarbox or letterbox once the window's shape differs by more than 0.01, and the window's own shape in the menus.
- Every scene camera has `Aspect Ratio` 0. [LOCAL]
- CameraLens.lua writes the 35 mm full-frame diagonal angle `fToFov(f) = 2·atan(43.2666/2f)` into `Field of View` every frame on the current camera, so a lens camera's own `Field of View` is overwritten. [LOCAL CameraLens.lua]
  A 70 mm lens gives 34.347°, applied as 25.760° vertical.
- `CameraGetFOV(cam)` answers the camera's FOV × FOV scale, the fields "Field of View" and "Field of View Scale" feed, and 0 without a camera. [EXE 0x7729c0]
- `CameraGetScreenPosFromWorldPos` projects through 0x5f87a0, and gives a silent script error and nil without a Camera. [EXE 0x5f87a0]

## Clip planes [EXE 0x5f38d0, 0x5f3930, 0x5fa58d, 0x5fa5f9, 0x5f4320]

- A camera agent's `Clip Plane - Near` and `Clip Plane - Far` feed Camera +0x174 and +0x178.
- Their setters are 0x5f38d0 (near) and 0x5f3930 (far), registered at 0x5fa58d and 0x5fa5f9.
- Both setters mark the projection dirty (Camera +0x163), and `_BuildProjectionMatrix` 0x5f4320 uses the two values.
- The near setter clamps to 0.1 only while [0xd892f4] < 0x18. [INF]
- Project.lua sets module_camera's defaults: far 600, near 0.25. [LOCAL Project.lua]
- Camera.lua warns in tool builds when far is above 1500. [LOCAL Camera.lua]
- Ep101 cameras override far often: TownFair's 48 cameras use 750, WildernessMine's 1000, others 610 to 1500. [LOCAL Ep101 scene data]
- The skydomes are 300 × `Render Global Scale` 2.5 = 750 from their centre, so they rely on those per-camera far planes; at the default 600 the horizon sky clips to the clear colour (TownFair's sky, WildernessMine's dome below the stars). [LOCAL]

## Depth buffer

- The projection 0x5f4320 maps the camera's own near and far planes to depth 0..1, the standard D3D mapping. [EXE 0x5f4320]
- The frame's depth is a 24-bit fixed-point D3D9 buffer. [INF]
  The PC D3D9 depth formats are D24S8 and D24X8, and the shadow maps are D24X8.
- Two surfaces whose depths differ by less than one 2^-24 step therefore tie, and the depth test settles the tie the same way every frame. [INF]
- Coplanar block faces of two meshes, whose depths differ only by their transforms' rounding, show no fighting in the exe's frames (the lava walls against the netherrack).
  [ORACLE ep102 NetherTransition]

## Rotations [EXE 0x675a00]

- The exe rotates a vector by a unit quaternion as q·v·q*, computed as t = 2·(q×v), then v + w·t + q×t; agent transforms go through it. [EXE 0x675a00]
