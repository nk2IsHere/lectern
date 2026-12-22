// What the brightness of a texel says about the block, for the physically
// based bodies of both kinds of scenes.

// The brightness as the eye takes it, 0 to 1.
float litHeight(vec3 linear) {
  return sqrt(clamp(dot(linear, vec3(0.3, 0.59, 0.11)), 0.0, 1.0));
}

// The brightness [here] of a texel, 0 for the darkest and 1 for the
// brightest one of its texture, whose brightness [range] holds. Without a
// range it compares with [mean], the brightness around it. A flat texture
// stays near the middle.
float litBright(vec2 range, float here, float mean) {
  if (range.y <= 0.0) return clamp((here - mean) * 2.5 + 0.5, 0.0, 1.0);
  float width = max(range.y - range.x, 0.1);
  return clamp((here - 0.5 * (range.x + range.y)) / width + 0.5, 0.0, 1.0);
}

// How strong a colour differs from grey, 0 to 1.
float litVivid(vec3 colour) {
  float most = max(colour.r, max(colour.g, colour.b));
  return most > 0.001 ? 1.0 - min(colour.r, min(colour.g, colour.b)) / most : 0.0;
}

// The slope of a bevel between two texels of heights [from] and [to]. Small
// steps are noise of the texture and stay flat.
float litStep(float from, float to) {
  float d = to - from;
  return sign(d) * max(abs(d) - 0.02, 0.0);
}

// The slopes of the block's height map along the two directions of the
// texture. A texel is flat but for a bevel of a quarter of a texel towards
// each neighbour of another height. Both texels of a border share its step.
vec2 litSlopes(vec2 inside, float here, float left, float right, float up, float down) {
  const float bevel = 0.25;
  vec2 low = step(inside, vec2(bevel)), high = step(1.0 - bevel, inside);
  return vec2(low.x * litStep(left, here) + high.x * litStep(here, right),
              low.y * litStep(up, here) + high.y * litStep(here, down)) * (0.5 / bevel);
}
