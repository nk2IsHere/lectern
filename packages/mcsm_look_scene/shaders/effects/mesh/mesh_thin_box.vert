// The vertex stage of mesh_four_lights for panes of glass without their rims,
// when the faults of the original games are corrected. A pane is a thin box, and
// panes beside each other show their rims as bright lines between them. The
// member detail_move holds the direction of the thin side in the mesh, as a pane
// has no detail texture. The vertices of the rims meet in one place, and the
// rims have no area then.
invariant gl_Position;

#include "bodies/four_lights_params.glsl"
#define MATERIAL_PARAMS_KEEP_ALIVE (materialRow(M_MODE).x)

#define HAS_MATERIAL_VERTEX
#include "bodies/scene/material_vertex.glsl"

out vec4 v_tt_light;
out vec4 v_tt_view;

#include "bodies/four_lights.glsl"

void Vertex(inout VertexInputs vertex) {
  v_tt_light = TtLit(TtFrame(vertex.world_position), normalize(TtFrame(vertex.world_normal)),
                     vertex.color.rgb);
  v_tt_view = vec4(normalize(TtFrame(vertex.camera_position - vertex.world_position)), 0.0);
  if (abs(dot(vertex.normal, materialRow(M_DETAIL_MOVE).xyz)) < 0.5) vertex.world_position = vertex.camera_position;
}

#include "bodies/scene/unskinned_body.glsl"
