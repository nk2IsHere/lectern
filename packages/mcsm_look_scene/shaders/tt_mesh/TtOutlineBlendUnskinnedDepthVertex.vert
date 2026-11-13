// S1's mesh, outline, particle and text programs in flutter_scene's
// material form (its surface and vertex bodies over its shader library):
// the cook's source (tools/mcsm cook/s1_programs.dart).
uniform MaterialParams {
  vec4 outline_on;
  vec4 sil_color;
  vec4 sil_invert;
  vec4 sil_params;
  vec4 cam_right;
  vec4 cam_up;
  vec4 cam_fwd;
  vec4 proj;
  vec4 lm;
  vec4 misc;
  vec4 fog_color;
  vec4 fog_params;
  vec4 shadow;
  vec4 shadow_light;
  vec4 shadow_screen;
  vec4 shadow_color;
  vec4 color_plane;
  vec4 uv_xform;
  vec4 uv_rot;
}
material_params;

#define MATERIAL_PARAMS_KEEP_ALIVE (material_params.outline_on.x)

uniform VertexKeepAlive { vec4 keep_alive; }
vertex_keep_alive;

#define HAS_MATERIAL_VERTEX
#include <material_vertex.glsl>

// Custom interpolants (vertex Vertex() -> fragment Surface()).
out float v_tt_fog;

#line 49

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
    vertex.world_position = vertex.camera_position + right * (ndc.x * d2 / p00) +
                            up * (ndc.y * d2 / p11) + fwd * d2;
  }

#include <flutter_scene_unskinned_depth_body.glsl>
