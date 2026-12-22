// The reflection of the drawn scene in a surface. The pass
// post/mirror_trace.frag has marched one ray for each place of the screen at
// half size. A texel projects its own direction by the length of that ray
// and reads a copy of the scene at half size with smaller mips
// (look_mirror.dart). An opaque surface reads the copy of the last frame at
// the place that the point had there. A blended one, which draws after the
// copy, reads this frame's.
//
// The specialization constant REFLECT is 0 without reflections.
// Scene.lookMirror is their strength, 0 for a view without a copy and below
// 0 while the last frame does not belong to this one.

// The light from the direction [to] at the place [from] and its share.
// [cone] is the tangent of the lobe.
vec4 mirrorOf(vec3 from, vec3 to, float cone) {
  vec4 clip = Camera.sViewProjectionMatrix * vec4(from, 1.0);
  ivec2 size = textureSize(Sampler_sLookTrace, 0);
  vec2 at = clip.xy / max(clip.w, 0.0001) * vec2(0.5, -0.5) + 0.5;
  // The one of the four rays around the place whose surface is the closest in
  // depth. At the edge of a surface the others leave from what is beside it.
#if MIRROR_NOW
  float depthHere = -clip.w;
#else
  float depthHere = clip.w;
#endif
  vec2 cell = at * vec2(size) - 0.5;
  vec4 depths = abs(textureGather(sampler2D(Sampler_sLookTrace, Sampler_sLookMirror_S), (floor(cell) + 1.0) / vec2(size), 2) - depthHere);
  ivec2 nearest = depths.x < depths.y ? ivec2(0, 1) : ivec2(1, 1);
  ivec2 other = depths.z < depths.w ? ivec2(1, 0) : ivec2(0, 0);
  if (min(depths.z, depths.w) < min(depths.x, depths.y)) nearest = other;
  vec4 ray = texelFetch(Sampler_sLookTrace, clamp(ivec2(floor(cell)) + nearest, ivec2(0), size - 1), 0);
  // The ray of another surface, such as one behind this pane.
  float share = ray.y * (1.0 - smoothstep(0.03, 0.06, (abs(ray.z - depthHere) - 0.2) / max(clip.w, 0.0001)));
  if (share <= 0.0) return vec4(0.0);
  vec4 point = vec4(from + to * ray.x, 1.0);
#if MIRROR_NOW
  vec4 seen = Camera.sViewProjectionMatrix * point;
#else
  vec4 seen = Camera.sPrevViewProjectionMatrix * point;
#endif
  if (seen.w <= 0.01) return vec4(0.0);
  float level = log2(max(cone * ray.x / seen.w * 0.25 * float(size.y) * Camera.sProjectionMatrix[1].y, 1.0));
  vec2 place = seen.xy / seen.w * vec2(0.5, -0.5) + 0.5;
  vec3 light = textureLod(sampler2D(Sampler_sLookMirror, Sampler_sLookMirror_S), place, max(level, ray.w)).rgb;
  return vec4(min(light, vec3(8.0)) / Camera.sExposure, share);
}
