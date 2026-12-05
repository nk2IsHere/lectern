// The body of the vertex stage of an unskinned mesh, flutter_scene 0.24.3's
// flutter_scene_unskinned_body.glsl with its inputs read in pulled form
// (pulled_vertex.glsl). Include material_vertex.glsl first and define
// Vertex(), PULL_MATERIAL_PARAMS and MATERIAL_PARAMS_KEEP_ALIVE.

uniform FrameInfo {
  mat4 camera_transform;
  vec3 camera_position;
  float depth_bias;
  // The draw's depth-layer offset (xy) and one instance tie-break rank's
  // (zw), see ApplyDepthOffset.
  vec4 depth_offset;
  // The same as slope-scaled offsets: x the draw's layer, z its tie-break
  // rank, y one instance rank's. See ApplySlopedDepthOffset.
  vec4 depth_slope;
}
frame_info;

#include "bodies/scene/depth_bias.glsl"
#include "bodies/scene/normal_transform.glsl"

#include "bodies/scene/pulled_vertex.glsl"

void main() {
  pullVertex();
#define in_position position
#define in_normal normal

  mat4 model_transform = mat4(model_transform_0, model_transform_1,
                              model_transform_2, model_transform_3);
  vec4 model_position = model_transform * vec4(in_position, 1.0);

  VertexInputs vertex;
  vertex.position = in_position;
  vertex.normal = in_normal;
  vertex.tangent = tangent;
  vertex.world_position = model_position.xyz;
  // The world matrix's 3 × 3 alone, as GameApp.exe takes a normal: no
  // inverse-transpose (formats/telltale/visual/shading.md "Vertex-lit and
  // skinned sets").
  vertex.world_normal = mat3(model_transform) * in_normal;
  vec3 world_tangent = mat3(model_transform) * tangent.xyz;
  float tangent_length_squared = dot(world_tangent, world_tangent);
  float tangent_sign = determinant(mat3(model_transform)) < 0.0
      ? -tangent.w : tangent.w;
  vertex.world_tangent = tangent_length_squared > 1e-10
      ? vec4(world_tangent * inversesqrt(tangent_length_squared), tangent_sign)
      : vec4(0.0);
  vertex.uv = texture_coords;
  vertex.uv1 = texture_coords_1;
  vertex.color = color * instance_color;
  vertex.camera_position = frame_info.camera_position;
  vertex.model_transform = model_transform;
  Vertex(vertex);

  v_position = vertex.world_position;
  vec3 draw_position = ApplyDepthBias(
      vertex.world_position, frame_info.camera_transform,
      frame_info.camera_position, frame_info.depth_bias);
  vec4 clip_position = frame_info.camera_transform * vec4(draw_position, 1.0);
  gl_Position = ApplySlopedDepthOffset(
      clip_position, frame_info.depth_offset, frame_info.depth_slope,
      model_transform_3.xyz, frame_info.camera_transform, draw_position,
      frame_info.camera_position, vertex.world_normal);
  v_viewvector = frame_info.camera_position - vertex.world_position;
  // Unit length before interpolation (UnitOrZero, normal_transform.glsl).
  v_normal = UnitOrZero(vertex.world_normal);
  v_texture_coords = vertex.uv;
  v_texture_coords_1 = vertex.uv1;
  v_color = vertex.color;
  v_tangent = vec4(UnitOrZero(vertex.world_tangent.xyz), vertex.world_tangent.w);

  gl_Position += KEEP_ALIVE *
      vec4(position + normal + vec3(texture_coords + texture_coords_1, 0.0) +
               color.xyz + tangent.xyz +
               model_transform_0.xyz + model_transform_1.xyz +
               model_transform_2.xyz + model_transform_3.xyz +
               instance_color.xyz,
           0.0);
  gl_Position.x += KEEP_ALIVE * MATERIAL_PARAMS_KEEP_ALIVE;
}
