// The vertex stage of S1's toon outline, the hull that the converter makes
// of a set (its outlineHull primitive) drawn pulled. SKINNED skins the hull in
// the stage with the draw's joints.
// static SKINNED
invariant gl_Position;

#include "bodies/outline_params.glsl"
#define MATERIAL_PARAMS_KEEP_ALIVE (material_params.outline_on.x)

#define HAS_MATERIAL_VERTEX
#include "bodies/scene/material_vertex.glsl"

out float v_tt_fog;

// VS 4002 in flutter_scene's frame: the vertex's NDC moves along the projected toon
// normal by (k/(0.606693·aspect·dc), k/(0.606693·dc)), dc = clamp(view depth, MinZ,
// MaxZ); its depth is pushed back by |P22·n.z|·0.001 in D3D NDC (never past far); the
// moved point is written back as the world position. Not drawn: behind the camera.
void Vertex(inout VertexInputs vertex) {
  vec3 right = material_params.cam_right.xyz;
  vec3 up = material_params.cam_up.xyz;
  vec3 fwd = material_params.cam_fwd.xyz;
  vec3 rel = vertex.world_position - vertex.camera_position;
  float d = dot(rel, fwd);
  v_tt_fog = clamp((d - material_params.fog_params.x) * material_params.fog_params.y, 0.0, 1.0) *
             material_params.fog_color.a * material_params.misc.z;
  if (material_params.outline_on.x < 0.5 || d <= material_params.proj.z * 0.5) {
    vertex.world_position = vertex.camera_position - fwd;
    return;
  }
  float p00 = material_params.proj.x;
  float p11 = material_params.proj.y;
  float zn = material_params.proj.z;
  float zf = material_params.proj.w;
  vec2 ndc = vec2(p00 * dot(rel, right), p11 * dot(rel, up)) / d;
  vec3 n = normalize(vertex.world_normal);
  vec3 nv = vec3(dot(n, right), dot(n, up), dot(n, fwd));
  float dc = clamp(d, material_params.sil_params.x, material_params.sil_params.y);
  float k = material_params.sil_params.z;
  vec2 off = vec2(k / max(0.606693 * (p11 / p00) * dc, 0.01), k / max(0.606693 * dc, 0.01));
  vec2 c = vec2(p00 * nv.x, p11 * nv.y);
  float l = length(c);
  if (l > 0.0) {
    ndc += c / l * off;
  }
  float p22 = zf / (zn - zf);
  float z = min(1.0, zf * (d - zn) / ((zf - zn) * d) + abs(p22 * nv.z) * 0.001);
  float d2 = zn * zf / (zf - z * (zf - zn));
  // The push above grows with the square of the distance. Some metres away the
  // ground hides the hull. Close by it is nothing for a side seen edge-on, whose
  // hull then shows through a face right behind it, such as an eyelid's.
  if (material_params.outline_on.z > 0.0) {
    d2 = min(d + clamp(d2 - d, material_params.outline_on.z, material_params.outline_on.w), zf);
  }
  vertex.world_position = vertex.camera_position + right * (ndc.x * d2 / p00) +
                          up * (ndc.y * d2 / p11) + fwd * d2;
}

#if SKINNED
#include "bodies/scene/skinned_body.glsl"
#else
#include "bodies/scene/unskinned_body.glsl"
#endif
