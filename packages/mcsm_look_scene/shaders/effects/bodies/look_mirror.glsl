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

#ifdef OPEN_WATER
// The rise of the ray that calm water would mirror
float mirrorCalm = 0.0;
#endif

// The light at the length [along] of the ray from [from] in the direction
// [to], from the mip [least] on. [cone] is the tangent of the lobe and [wide]
// the count of pixels on a side of the texel, which shows the mean of what it
// covers. [beside] is the way on the screen to the ray's own cell.
vec3 mirrorLight(vec3 from, vec3 to, float along, vec2 beside, float cone, float wide, float least) {
  vec4 point = vec4(from + to * along, 1.0);
#if MIRROR_NOW
  vec4 seen = Camera.sViewProjectionMatrix * point;
#else
  vec4 seen = Camera.sPrevViewProjectionMatrix * point;
#endif
  seen.w = max(seen.w, 0.01);
  // The copy has half the pixels of the screen on a side.
  float lobe = cone * along / seen.w * 0.25 * float(textureSize(Sampler_sLookMirror, 0).y) * Camera.sProjectionMatrix[1].y;
  float level = max(log2(max(max(lobe, 0.5 * wide), 1.0)), least);
  vec2 place = seen.xy / seen.w * vec2(0.5, -0.5) + 0.5;
#ifdef OPEN_WATER
  // Below the place that calm water would mirror lies the water itself. The
  // copy has its ground there, which a wave must not show.
  vec4 calm = Camera.sViewProjectionMatrix * vec4(from + vec3(to.x, abs(mirrorCalm), to.z) * along, 1.0);
  place.y = min(place.y, calm.y / max(calm.w, 0.01) * -0.5 + 0.5);
#endif
  place += beside;
  vec3 light = textureLod(sampler2D(Sampler_sLookMirror, Sampler_sLookMirror_S), place, level).rgb;
  return min(light, vec3(8.0)) / Camera.sExposure;
}

// The light from the direction [to] at the place [from] and its share.
// [shift] is the way in pixels to the centre of the texel, whose ray it takes.
vec4 mirrorOf(vec3 from, vec3 to, float cone, float wide, vec2 shift) {
  float away = depth.w * Camera.sCameraFar;
  ivec2 size = textureSize(Sampler_sLookTrace, 0);
  vec2 at = (gl_FragCoord.xy + shift) * Camera.sBackbufferParams.xy;
  // An opaque surface takes the ray of its cell.
#if !MIRROR_NOW
  float depthHere = away;
  ivec2 chosen = clamp(ivec2(at * vec2(size)), ivec2(0), size - 1);
#else
  float depthHere = -away;
  // The one of the four rays around the place whose surface is the closest in
  // depth. At the edge of a surface the others leave from what is beside it.
  vec2 cell = at * vec2(size) - 0.5;
  vec4 depths = abs(textureGather(sampler2D(Sampler_sLookTrace, Sampler_sLookMirror_S), (floor(cell) + 1.0) / vec2(size), 2) - depthHere);
  ivec2 nearest = depths.x < depths.y ? ivec2(0, 1) : ivec2(1, 1);
  ivec2 right = depths.z < depths.w ? ivec2(1, 0) : ivec2(0, 0);
  if (min(depths.z, depths.w) < min(depths.x, depths.y)) nearest = right;
  ivec2 chosen = clamp(ivec2(floor(cell)) + nearest, ivec2(0), size - 1);
#endif
  vec4 ray = texelFetch(Sampler_sLookTrace, chosen, 0);
  // The ray of another surface, such as one behind this pane.
  float share = ray.y * (1.0 - smoothstep(0.03, 0.06, (abs(ray.z - depthHere) - 0.2) / max(away, 0.0001)));
  if (share <= 0.0) return vec4(0.0);
  vec3 light = mirrorLight(from, to, ray.x, vec2(0.0), cone, wide, ray.w);
  vec4 other = texelFetch(Sampler_sLookTraceOther, chosen, 0);
  if (other.y > 0.02) {
    light = mix(light, mirrorLight(from, to, other.x, other.zw, cone, wide, max(ray.w, 1.0)), other.y);
  }
  return vec4(light, share);
}
