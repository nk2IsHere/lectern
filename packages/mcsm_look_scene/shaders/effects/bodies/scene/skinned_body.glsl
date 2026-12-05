// The body of the vertex stage of a skinned mesh, flutter_scene's
// flutter_scene_skinned_body.glsl with the joints in a uniform block in place
// of a texture and its inputs read in pulled form (pulled_vertex.glsl). Each
// joint is the 16 floats that the texture's four texels held, column by
// column. Include material_vertex.glsl, define Vertex(), PULL_MATERIAL_PARAMS
// and MATERIAL_PARAMS_KEEP_ALIVE first.

uniform FrameInfo {
  mat4 model_transform;
  mat4 camera_transform;
  vec3 camera_position;
  float enable_skinning;
  float joint_texture_size;
  float depth_bias;
  // The draw's depth-layer offset (xy) and its slope-scaled layer (z) and
  // tie-break (w) offsets. A skinned draw is never instanced and has no
  // instance rank. See ApplySlopedDepthOffset.
  vec4 depth_offset;
}
frame_info;

#include "bodies/scene/depth_bias.glsl"
#include "bodies/scene/normal_transform.glsl"

// The builder's largest palette. The slices' largest is 143 joints.
uniform JointInfo {
  mat4 joints[192];
}
joint_info;

mat4 GetJoint(float joint_index) {
  return joint_info.joints[int(joint_index)];
}

#include "bodies/scene/pulled_vertex.glsl"

void main() {
  pullVertex();
#define in_position position
#define in_normal normal

  mat4 skin_matrix;
  if (frame_info.enable_skinning == 1) {
    // Exports often sum to slightly under 1, and a joint matrix carries the
    // model's world position, which the deficit scales too (a 0.98 vertex
    // lands 60 m short at 3 km). The weights are normalized, the first joint
    // taken when all are zero.
    float weight_sum = weights.x + weights.y + weights.z + weights.w;
    vec4 w = weight_sum > 0.0 ? weights / weight_sum : vec4(1.0, 0.0, 0.0, 0.0);
    skin_matrix = GetJoint(joints.x) * w.x + GetJoint(joints.y) * w.y +
                  GetJoint(joints.z) * w.z + GetJoint(joints.w) * w.w;
  } else {
    skin_matrix = mat4(1);
  }

  vec4 skinned_position = skin_matrix * vec4(in_position, 1.0);
  vec3 skinned_normal = mat3(skin_matrix) * in_normal;
  mat4 combined_transform = frame_info.model_transform * skin_matrix;
  vec4 model_position = combined_transform * vec4(in_position, 1.0);

  VertexInputs vertex;
  vertex.position = skinned_position.xyz;
  vertex.normal = skinned_normal;
  vertex.tangent = vec4(mat3(skin_matrix) * tangent.xyz, tangent.w);
  vertex.world_position = model_position.xyz;
  // The blend's and the world's 3 × 3, as GameApp.exe takes a skinned
  // normal (formats/telltale/visual/shading.md "Vertex-lit and skinned
  // sets"), as the skinning dispatch writes it.
  vertex.world_normal = mat3(combined_transform) * in_normal;
  vec3 world_tangent = mat3(combined_transform) * tangent.xyz;
  float tangent_length_squared = dot(world_tangent, world_tangent);
  float tangent_sign = determinant(mat3(combined_transform)) < 0.0
      ? -tangent.w : tangent.w;
  vertex.world_tangent = tangent_length_squared > 1e-10
      ? vec4(world_tangent * inversesqrt(tangent_length_squared), tangent_sign)
      : vec4(0.0);
  vertex.uv = texture_coords;
  vertex.uv1 = texture_coords_1;
  vertex.color = color;
  vertex.camera_position = frame_info.camera_position;
  // vertex.position is skinned already: the object-to-world transform that
  // Vertex() receives is the node transform alone.
  vertex.model_transform = frame_info.model_transform;
  Vertex(vertex);

  v_position = vertex.world_position;
  vec3 draw_position = ApplyDepthBias(
      vertex.world_position, frame_info.camera_transform,
      frame_info.camera_position, frame_info.depth_bias);
  vec4 clip_position = frame_info.camera_transform * vec4(draw_position, 1.0);
  gl_Position = ApplySlopedDepthOffset(
      clip_position, vec4(frame_info.depth_offset.xy, 0.0, 0.0),
      vec4(frame_info.depth_offset.z, 0.0, frame_info.depth_offset.w, 0.0),
      vec3(0.0), frame_info.camera_transform, draw_position,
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
               joints.xyz + weights.xyz,
           0.0);
  gl_Position.x += KEEP_ALIVE * MATERIAL_PARAMS_KEEP_ALIVE;
}
