// One thread per 32-pixel froxel: a bitmask of the lights that can reach it.
// Depth slices are logarithmic. A light is out when the froxel lies wholly
// beyond its range along the line from the light to the froxel's centre; a spot
// is also out when the froxel lies behind the cone's edge plane on that line.
struct Froxel {
  vec3 nearLow, farHigh, centre;
  float nearRight, nearBottom, farLeft, farTop;
};

// The froxel's closest approach along n, measured from the plane through at.
float closest(Froxel f, vec3 n, vec3 at) {
  float d = fma(n.z, at.z, fma(n.y, at.y, n.x * at.x));
  float near = min(f.nearRight * n.x, f.nearLow.x * n.x) - d + min(f.nearBottom * n.y, f.nearLow.y * n.y);
  float far = min(f.farLeft * n.x, f.farHigh.x * n.x) - d + min(f.farTop * n.y, f.farHigh.y * n.y);
  return min(fma(n.z, f.farHigh.z, far), fma(n.z, f.nearLow.z, near));
}

vec3 inverseLength(vec3 v) {
  return v * inversesqrt(fma(v.z, v.z, fma(v.y, v.y, v.x * v.x)));
}

bool reaches(Froxel f, int light) {
  vec4 c0 = Camera.sViewMatrix[0], c1 = Camera.sViewMatrix[1], c2 = Camera.sViewMatrix[2];
  vec4 place = uintBitsToFloat(LightEnvDataHigh.sLightEnvPositionData[light]);
  float inverseRange = unpackHalf2x16(LightEnvDataHigh.sLightEnvPositionData[light].w).x;
  float range = 1.0 / inverseRange;
  vec3 at = fma(place.zzz, c2.xyz, fma(place.xxx, c0.xyz, c1.xyz * place.y)) + Camera.sViewMatrix[3].xyz;
  vec3 toFroxel = fma(f.centre, vec3(0.5), -at);
  if (closest(f, inverseLength(toFroxel), at) >= abs(range)) {
    return false;
  }
  // A negative range marks a spot; its axis and cone cosine sit 128 rows on.
  if (inverseRange < 0.0) {
    vec4 spot = uintBitsToFloat(LightEnvDataHigh.sLightEnvDirectionData[light]);
    float cone = unpackHalf2x16(LightEnvDataHigh.sLightEnvDirectionData[light].w).x;
    vec3 axis = fma(spot.zzz, c2.yzx, fma(spot.xxx, c0.yzx, c1.yzx * spot.y));
    float along = cone * abs(range);
    float across = abs(range) * sqrt(fma(-cone, cone, 1.0));
    vec3 side = inverseLength(fma(axis.zxy, toFroxel.yzx, -(toFroxel * axis)));
    vec3 edge = fma(axis, vec3(along), across * fma(side, axis.zxy, -(axis.yzx * side.yzx)));
    vec3 plane = inverseLength(fma(side.zxy, edge.yzx, -(side * edge)));
    if (closest(f, plane, at) >= 0.0) {
      return false;
    }
  }
  return true;
}

void shaderMain() {
  uvec3 id = gl_GlobalInvocationID;
  if (any(greaterThanEqual(ivec2(id.xy), Camera.sViewportInt.xy))) {
    return;
  }
  vec3 slices = texelFetch(sLightEnvDepthParameters, 0).xyz;
  float z = float(id.z);
  float near = id.z != 0u ? exp2((z - slices.y) / slices.x) : slices.z;
  float far = exp2((float(id.z + 1u) - slices.y) / slices.x);

  vec4 c5 = vec4(Camera.sTanCameraHFOV, Camera.sTanCameraVFOV, Camera.sCameraNear, Camera.sCameraFar);
  float halfHeight = c5.y * c5.w * 0.5;
  float halfWidth = halfHeight * Camera.sCameraAspectRatio;
  vec2 texel = Camera.sInvGameSize;
  vec2 low = fma(vec2(id.xy) * 32.0 * texel, vec2(2.0, -2.0), vec2(-1.0, 1.0));
  vec2 high = fma(fma(vec2(id.xy), vec2(32.0), vec2(32.0)) * texel, vec2(2.0, -2.0), vec2(-1.0, 1.0));
  low *= vec2(halfWidth, halfHeight);
  high *= vec2(halfWidth, halfHeight);

  Froxel f;
  f.nearLow = vec3(near * low, -near * c5.w);
  f.farHigh = vec3(far * high, -far * c5.w);
  f.centre = f.nearLow + f.farHigh;
  f.nearRight = near * high.x;
  f.nearBottom = near * high.y;
  f.farLeft = far * low.x;
  f.farTop = far * low.y;

  uvec4 words = uvec4(0u);
  int count = int(min(LightEnv.sLightEnvCount, 128u));
  for (int light = 0; light < count; light++) {
    if (reaches(f, light)) {
      words[light >> 5] |= 1u << (light & 31);
    }
  }
  imageStore(u0, ivec3(id), words);
}
