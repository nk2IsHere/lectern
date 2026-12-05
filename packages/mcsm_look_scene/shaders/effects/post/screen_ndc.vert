// The full-screen stage of S1's post passes, flutter_scene's: a 6-vertex
// buffer of NDC positions that covers the screen, with the UV derived from
// the position. V grows downward, origin at the top, the usual texture
// sampling convention. A pass that samples a render target accounts for that
// target's Y orientation on each backend itself (post/scene_resolve's
// flip_y).
invariant gl_Position;
layout(location = 0) in vec2 vsi0_POSITION0;
vec2 position;

out vec2 v_uv;

void main() {
  position = vsi0_POSITION0;
  v_uv = vec2(position.x * 0.5 + 0.5, 0.5 - position.y * 0.5);
  gl_Position = vec4(position.x, position.y, 0.0, 1.0);
}
