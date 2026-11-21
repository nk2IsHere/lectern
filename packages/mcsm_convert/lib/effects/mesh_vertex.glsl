// The Mesh vertex stage: object to world, the normal, UVs, and the per-vertex
// ambient light the pixel stage picks up as COLOR0 and COLOR1.
// SURFACE

#ifdef BufferLightAmbient_B
// A colour channel of the ambient light: Geomerics' non-linear L1 fit.
float ambientChannel(vec4 sh, vec3 normal) {
  float r1 = dot(sh.yzw, sh.yzw);
  float rs = inversesqrt(max(r1, 0.0001));
  float ratio = (rs * r1) / max(sh.x, 0.0001);
  float q = dot(normal, rs * sh.yzw) * 0.5 + 0.5;
  float qp = exp2(log2(max(q, 0.0001)) * (ratio * 2.0 + 1.0));
  float a = ratio * 2.0 + 2.0;
  float fit = (1.0 - ratio) / (1.0 + ratio) * (1.0 - a * qp) + qp * a;
  return r1 != 0.0 ? fit * sh.x : sh.x;
}

vec3 ambient(vec3 normal) {
  vec3 a = max(vec3(ambientChannel(LightAmbient.sLightAmbientSHR, normal),
                    ambientChannel(LightAmbient.sLightAmbientSHG, normal),
                    ambientChannel(LightAmbient.sLightAmbientSHB, normal)), vec3(0.0));
#ifdef CIN_LIGHTING
  float luminance = dot(a, vec3(0.3, 0.59, 0.11));
  a = LightCin.sLightCinEnlightenSaturation * (a - luminance) + luminance;
  return a * (LightEnv.sLightEnvEnlightenIntensity * LightCin.sLightCinEnlightenIntensity);
#else
  return a * LightEnv.sLightEnvEnlightenIntensity;
#endif
}
#endif

// Every pass of a mesh computes position by these exact operations: a depth
// test between passes fails on a difference of one bit.
float row(vec3 v, vec4 r) {
  return fma(v.z, r.z, fma(v.y, r.y, v.x * r.x));
}

#ifndef IN_TEXCOORD7
vec3 toWorld(vec3 v) {
  return vec3(row(v, Object.sWorldMatrix[0]), row(v, Object.sWorldMatrix[1]), row(v, Object.sWorldMatrix[2]));
}
#endif

vec4 toClip(vec3 p) {
  vec4 c = p.y * Camera.sViewProjectionMatrix[1];
  c = fma(vec4(p.x), Camera.sViewProjectionMatrix[0], c);
  c = fma(vec4(p.z), Camera.sViewProjectionMatrix[2], c);
  return c + Camera.sViewProjectionMatrix[3];
}

// A zero vector stays usable: the unit diagonal stands in for it.
vec3 unit(vec3 v) {
  float l2 = dot(v, v);
  return l2 > 0.0 ? v * inversesqrt(l2) : vec3(0.57735026);
}

void shaderMain() {
#ifdef SURFACE_ANIMATED
  vec3 world = surfaceWorld();
  vec3 normal = surfaceWorldNormal();
#elif defined(IN_TEXCOORD7)
  // Skinning has already put the vertex in the world.
  vec3 world = IN_TEXCOORD7;
  vec3 normal = IN_NORMAL0;
#else
  vec4 p = IN_POSITION0;
  vec3 local = fma(p.xyz, Instance.sMeshPositionScale, p.w * Instance.sMeshPositionWScale) + Instance.sMeshPositionOffset;
  vec3 world = toWorld(local) + vec3(Object.sWorldMatrix[0].w, Object.sWorldMatrix[1].w, Object.sWorldMatrix[2].w);
  vec3 normal = unit(toWorld(IN_NORMAL0));
#endif

#ifdef V_TEXCOORD0
  OUT(V_TEXCOORD0, surfaceUv());
#endif
#ifdef SURFACE_ANIMATED
#ifdef V_COLOR0
  OUT(V_COLOR0, surfaceLight());
  OUT(V_COLOR1, surfaceSpecularLight());
#endif
#elif defined(BufferLightAmbient_B) && defined(V_COLOR0)
  vec3 toEye = normalize(Camera.sCameraPosition - world);
  OUT(V_COLOR0, vec4(ambient(normal), 0.0));
  OUT(V_COLOR1, vec4(ambient(reflect(-toEye, normal)), 0.0));
#endif
#ifdef V_TEXCOORD2
  vec2 lightmap = vec2(0.0), enlighten = vec2(0.0);
#ifdef IN_TEXCOORD5
  lightmap = IN_TEXCOORD5 * Instance.sLightmapTransform.zw + Instance.sLightmapTransform.xy;
#endif
#ifdef IN_TEXCOORD4
  enlighten = IN_TEXCOORD4 * Object.sEnlightenUVTransform.xy + Object.sEnlightenUVTransform.zw;
#endif
  OUT(V_TEXCOORD2, vec4(lightmap, enlighten));
#endif
#ifdef V_TEXCOORD3
#if defined(IN_TEXCOORD7)
  OUT(V_TEXCOORD3, IN_TANGENT0);
#elif defined(IN_TANGENT0)
  OUT(V_TEXCOORD3, vec4(unit(toWorld(IN_TANGENT0.xyz)), IN_TANGENT0.w));
#else
  // A vertex format without tangents: the exe's shader writes the object's
  // z axis in the world (Ep205's 3259dcd43a6243d2, 1c25e0b380f870f1).
  OUT(V_TEXCOORD3, vec4(unit(toWorld(vec3(0.0, 0.0, 1.0))), 1.0));
#endif
#endif
#ifdef V_TEXCOORD1
  OUT(V_TEXCOORD1, surfaceUv1());
#endif
#ifdef V_TEXCOORD4
#ifdef SURFACE_ANIMATED
  OUT(V_TEXCOORD4, surfaceDepth());
#else
  float depth = -dot(vec4(world, 1.0), Camera.sTransposeViewZ) / Camera.sCameraFar;
  OUT(V_TEXCOORD4, vec4(0.0, 0.0, 0.0, min(depth, 1.0)));
#endif
#endif
#ifdef V_TEXCOORD5
  OUT(V_TEXCOORD5, vec4(normal, 0.0));
#endif
#ifdef V_TEXCOORD6
  OUT(V_TEXCOORD6, vec4(world, 0.0));
#endif
  OUT(V_POSITION, toClip(world));
}
