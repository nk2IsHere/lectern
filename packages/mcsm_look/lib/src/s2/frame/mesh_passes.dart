import 'frame_builder.dart';

/// CS_ApplySkinning for every posed mesh in view (formats/s2/frame.md).
void s2AddSkinning(S2Frame f) {}

/// The G-buffer pass: opaque meshes' normals, motion and depth.
void s2AddGBuffer(S2Frame f) {}

/// The main pass: every mesh lit, into the HDR target and the glow mask.
void s2AddMainPass(S2Frame f) {}
