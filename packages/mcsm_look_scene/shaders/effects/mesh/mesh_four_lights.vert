// The vertex stage of S1's main pass of a mesh, GameApp.exe's mesh programs:
// a mesh lit per vertex by four selected lights and the spherical harmonics
// (vs 907/909, programs 12 to 23) in flutter_scene's material form, drawn
// pulled. The stages of the main pass, the outlines' sets, the shadow
// casters, the occlusion, the linear depth and the glow masks pair with it.
// SKINNED skins the mesh in the stage with the draw's joints. A skinned mesh
// that the frame skinned once draws unskinned.
// static SKINNED
invariant gl_Position;

#include "bodies/four_lights_params.glsl"
#define MATERIAL_PARAMS_KEEP_ALIVE (material_params.mode.x)

#define HAS_MATERIAL_VERTEX
#include "bodies/scene/material_vertex.glsl"

out vec4 v_tt_light;
out vec4 v_tt_view;

#include "bodies/four_lights.glsl"

void Vertex(inout VertexInputs vertex) {
  v_tt_light = TtLit(TtFrame(vertex.world_position), normalize(TtFrame(vertex.world_normal)),
                     vertex.color.rgb);
  // The unit view vector per vertex (VS: nrm(camera − position)). The pixel
  // stage reads it interpolated, not renormalised (ps 18, 1413).
  v_tt_view = vec4(normalize(TtFrame(vertex.camera_position - vertex.world_position)), 0.0);
}

#if SKINNED
#include "bodies/scene/skinned_body.glsl"
#else
#include "bodies/scene/unskinned_body.glsl"
#endif
