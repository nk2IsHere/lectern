// flutter_scene's surface debug views, compiled out: the same functions,
// inert, which the material programs call. flutter_scene's views and their
// DebugViewInfo block are left out of this copy.

#ifndef MATERIAL_DEBUG_GLSL_
#define MATERIAL_DEBUG_GLSL_

float DebugViewMode() { return 0.0; }

vec4 DebugViewSplit(vec4 debug, vec4 lit) { return lit; }

vec4 DebugSurfaceOutput(MaterialInputs material) { return vec4(0.0); }

vec4 DebugSurfaceOutputLeft(MaterialInputs material) { return vec4(0.0); }

bool DebugViewNeedsShaded() { return true; }

vec4 DebugViewOutput(MaterialInputs material, vec4 shaded) {
#ifndef FLUTTER_SCENE_NO_VIEW_INFO
  // The views read ViewInfo, which kept the block bound in materials that
  // read it nowhere else. Declared but unread, it reflects at binding 0 and
  // collides with the vertex stage's FrameInfo on Vulkan (see
  // material_varyings.glsl). camera_forward.w is 0 or 1, so this never fires.
  if (view_info.camera_forward.w < -1.0) {
    return vec4(view_info.camera_forward.xyz, 0.0);
  }
#endif  // FLUTTER_SCENE_NO_VIEW_INFO
  return shaded;
}

#endif // MATERIAL_DEBUG_GLSL_
