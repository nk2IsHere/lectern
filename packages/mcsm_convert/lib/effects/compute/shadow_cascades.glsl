// One thread per cascade, after the depth reduction: the frame's depth range
// (MANUAL_DEPTH_RANGE: the camera's and the view's bounds alone) splits into
// cascades on a blend of logarithmic and uniform steps, each slice of the
// camera frustum gets a fitted orthographic matrix, and the blur width that
// matrix implies picks which blur passes run, as indirect dispatch sizes.
// Output per cascade, in rows after 13 * cascade: 1-3 the matrix, 4-5 its
// texture form, 3 and 6 the depth row, 7 the blur width, 8-13 the clip planes.
float rangeLow, rangeHigh;

float splitAt(float t) {
  float lambda = Shadow.sShadowCascadeSplitLambda;
  float logarithmic = rangeLow * exp2(log2(rangeHigh / rangeLow) * t);
  float uniformStep = fma(rangeHigh - rangeLow, t, rangeLow);
  return fma(lambda, logarithmic, uniformStep * (1.0 - lambda));
}

vec3 frustumPoint(vec4 base, float z) {
  vec4 p = fma(vec4(z), Camera.sInvViewProjectionMatrix[2], base) + Camera.sInvViewProjectionMatrix[3];
  return p.xyz / p.w;
}

vec3 inLight(vec3 p) {
  vec3 v = fma(p.zzz, Shadow.sShadowViewMatrix[2].xyz, fma(p.xxx, Shadow.sShadowViewMatrix[0].xyz, p.yyy * Shadow.sShadowViewMatrix[1].xyz));
  return v + Shadow.sShadowViewMatrix[3].xyz;
}

float sceneDepth(vec3 p) {
  return -(fma(p.z, Shadow.sShadowViewMatrix[2].z, fma(p.x, Shadow.sShadowViewMatrix[0].z, Shadow.sShadowViewMatrix[1].z * p.y)) + Shadow.sShadowViewMatrix[3].z);
}

vec4 planeOf(vec4 p) {
  return p * inversesqrt(fma(p.z, p.z, fma(p.y, p.y, p.x * p.x)));
}

void shaderMain() {
  int id = int(gl_GlobalInvocationID.x);
  float cameraNear = Camera.sCameraNear, cameraFar = Camera.sCameraFar;
  float span = cameraFar - cameraNear;
#ifdef MANUAL_DEPTH_RANGE
  // The scene's own bounds: the camera's clip range narrowed by the view's.
  rangeLow = max(cameraNear, Shadow.sShadowMinDepth);
  rangeHigh = min(cameraFar, Shadow.sShadowMaxDepth);
#else
  vec4 reduced = texelFetch(sBufferDepthRange, 0);
  rangeLow = max(fma(reduced.y, span, cameraNear), Shadow.sShadowMinDepth);
  rangeHigh = min(fma(reduced.w, span, cameraNear), Shadow.sShadowMaxDepth);
#endif
  float count = Shadow.sShadowCascadeCount;

  if (id == 0) {
    float toUnit = 1.0 / cameraFar;
    vec4 splits = vec4(splitAt(1.0 / count), splitAt(2.0 / count), splitAt(3.0 / count), splitAt(4.0 / count));
    imageStore(u0, 0, splits * toUnit);
  }

  float from = (splitAt(float(id) / count) - cameraNear) / span;
  float to = (splitAt(float(id + 1) / count) - cameraNear) / span;

  // The slice's eight corners, from the frustum's edges between its end planes.
  vec2 ends = fma(vec2(-cameraNear), Camera.sProjectionMatrix[2].zw, Camera.sProjectionMatrix[3].zw);
  float nearZ = ends.x / ends.y;
  float farZ = 1.0 - nearZ;
  vec4 c24 = Camera.sInvViewProjectionMatrix[0], c25 = Camera.sInvViewProjectionMatrix[1];
  vec4 edges[4] = vec4[4](-c24 - c25, -c24 + c25, c24 + c25, c24 - c25);
  vec3 low = vec3(99999.0), high = vec3(-99999.0);
  for (int i = 0; i < 4; i++) {
    vec3 nearPoint = frustumPoint(edges[i], nearZ);
    vec3 along = frustumPoint(edges[i], farZ) - nearPoint;
    vec3 a = inLight(fma(along, vec3(from), nearPoint));
    vec3 b = inLight(fma(along, vec3(to), nearPoint));
    low = min(low, min(a, b));
    high = max(high, max(a, b));
  }

  vec3 s0 = Shadow.sShadowSceneMin, s1 = Shadow.sShadowSceneMax;
  float sceneLow = 99999.0, sceneHigh = -99999.0;
  for (int i = 0; i < 8; i++) {
    float d = sceneDepth(vec3((i & 4) != 0 ? s1.x : s0.x, (i & 2) != 0 ? s1.y : s0.y, (i & 1) != 0 ? s1.z : s0.z));
    sceneLow = min(sceneLow, d);
    sceneHigh = max(sceneHigh, d);
  }

  float clipNear = max(-high.z, sceneLow);
  float clipFar = min(-low.z, sceneHigh);
  float sceneScale = 1.0 / (sceneLow - sceneHigh);
  float sceneOffset = sceneLow * sceneScale;
  float clipScale = 1.0 / (clipNear - clipFar);
  float clipOffset = clipNear * clipScale;
  vec2 size = high.xy - low.xy;
  vec2 inverseSize = vec2(1.0) / size;
  vec2 scale = inverseSize + inverseSize;
  vec2 offset = inverseSize * -(high.xy + low.xy);

  // Rows of the light matrix put through the fit, kept by output row.
  vec4 x, y, z, depth, w;
  for (int i = 0; i < 4; i++) {
    vec4 l = Shadow.sShadowViewMatrix[i];
    x[i] = fma(l.w, offset.x, l.x * scale.x);
    y[i] = fma(l.w, offset.y, l.y * scale.y);
    z[i] = fma(l.w, sceneOffset, l.z * sceneScale);
    depth[i] = fma(l.w, clipOffset, l.z * clipScale);
    w[i] = l.w;
  }

  float resolution = float(Shadow.sShadowMapResolution);
  float width = clamp(Shadow.sShadowSoftness * 0.5 * resolution / sqrt(size.y * size.x), 0.0, 4.5);
  int radius = min(int(width + 0.5), 4);

  // Pass pairs of radius 1 to 4 each have two dispatch sizes; only one pair runs.
  uint rows = Shadow.sShadowMapResolution;
  uint sizes[6] = uint[6](1u, rows, 1u, rows, 1u, 1u);
  int live = max(radius, 1) - 1;
  for (int i = 0; i < 24; i++) {
    imageStore(u1, id * 24 + i, uvec4(i / 6 == live ? sizes[i % 6] : 0u));
  }

  int row = id * 13;
  imageStore(u0, row + 1, x);
  imageStore(u0, row + 2, y);
  imageStore(u0, row + 3, depth);
  imageStore(u0, row + 4, fma(w, vec4(0.5), x * 0.5));
  imageStore(u0, row + 5, fma(w, vec4(0.5), y * -0.5));
  imageStore(u0, row + 6, depth);
  imageStore(u0, row + 7, vec4(width, 0.0, 0.0, 0.0));
  imageStore(u0, row + 8, planeOf(z));
  imageStore(u0, row + 9, planeOf(w + x));
  imageStore(u0, row + 10, planeOf(w - x));
  imageStore(u0, row + 11, planeOf(w - y));
  imageStore(u0, row + 12, planeOf(w + y));
  imageStore(u0, row + 13, planeOf(w - z));
}
