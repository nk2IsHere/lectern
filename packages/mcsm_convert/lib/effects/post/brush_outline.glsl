// The brush look's offsets: how far to push each pixel's lookup along the
// outline's direction, bent toward the surface's facing near the camera,
// scaled by depth and, with the brush's depth of field, by distance and the
// vignette, held back where the pushed lookup lands on nearer geometry. The
// simple form reads the colour at the pushed place instead of writing the
// offset.
// Features: DOF_VIGNETTE BRUSH_OUTLINE BRUSH_DEPTH_OF_FIELD
#if defined(BRUSH_OUTLINE) || defined(BRUSH_DEPTH_OF_FIELD)
// The offset before its last factor, and that factor.
vec3 brushOffset(vec2 uv) {
  vec4 t = SAMPLE_LOD(Sampler_sPostInput0, uv);
  vec2 dir = fma(t.xy, vec2(2.0), vec2(-1.0));
  vec2 behind = fma(-(dir * Camera.sBackbufferParams.xy), vec2(8.0), uv);
  vec4 g = SAMPLE_LOD(Sampler_sGBuffer1Map, behind);
  float there = SAMPLE_LOD(Sampler_sLinearDepthMap, behind).x;
  vec2 facing = fma(g.xy, vec2(2.0), vec2(-1.0));
  float k = clamp(fma(dir.y, facing.y, dir.x * facing.x), 0.0, 1.0);
  vec2 bend = fma(-dir, vec2(k), facing);
  vec2 offset = dir * k;
  float here = SAMPLE_LOD(Sampler_sLinearDepthMap, uv).x;
  float d = min(here, there);
  float near = clamp(d * Brush.sBrushInvFar, 0.0, 1.0);
  offset = fma(vec2(near * near), bend, offset);
  offset = offset * min(Brush.sBrushFilterSize / vec2(d), Brush.sBrushFilterMax);
  float scale = fma(t.w, Brush.sBrushOutlineScale - Brush.sBrushNearScale, Brush.sBrushNearScale);
  float far = clamp((d - Brush.sBrushFar + 0.0002) * 500.0, 0.0, 1.0);
  scale = fma(far, Brush.sBrushFarScale - scale, scale);
  float edge = clamp(far + g.z, 0.0, 1.0);
#ifdef BRUSH_DEPTH_OF_FIELD
  float brushFar = clamp((max(d, Brush.sBrushFar) - Brush.sBrushFar) * Brush.sBrushFarRamp, 0.0, 1.0);
  float dofFar = min(clamp((max(d, Post.sDepthOfFieldFar) - Post.sDepthOfFieldFar) * Post.sDepthOfFieldFarRamp, 0.0, 1.0),
                     Post.sDepthOfFieldFarMax);
  scale = fma(dofFar, Brush.sBrushFarScaleBoost, scale);
  offset = edge * (offset * scale);
#ifdef DOF_VIGNETTE
  vec2 p = fma(uv, vec2(2.0), vec2(-1.0));
  float vignette = min(exp2(log2(fma(p.y, p.y, p.x * p.x) * 0.5) * Post.sVignetteFalloff), 1.0);
  brushFar = fma(vignette, Post.sVignetteRange, Post.sVignetteStart) + brushFar;
#endif
  float m = sqrt(min(t.w * brushFar, Brush.sBrushFarMaxScale));
  m = clamp(g.w + g.w, 0.0, 1.0) * max(m, clamp((g.w - 0.5) * 2.0, 0.0, 1.0));
#ifdef BRUSH_OUTLINE
  m = max(m, t.z);
#endif
  // Held back where the pushed lookup lands on nearer geometry.
  float nearer = clamp((here - SAMPLE_LOD(Sampler_sLinearDepthMap, fma(offset, vec2(m), uv)).x) * 500.0, 0.0, 1.0);
  return vec3(m * offset, fma(-nearer, nearer, 1.0));
#else
  return vec3(edge * (scale * offset), t.z);
#endif
}
#endif

void shaderMain() {
#if defined(BRUSH_OUTLINE) || defined(BRUSH_DEPTH_OF_FIELD)
  vec2 uv = IN_TEXCOORD0.xy;
  vec3 offset = brushOffset(uv);
#ifdef BRUSH_SIMPLE
  OUT(o0, SAMPLE_LOD(Sampler_sPostInput1, fma(offset.xy, offset.zz, uv)));
#else
  OUT(o0, vec4(offset.z * offset.xy, 0.0, 0.0));
#endif
#elif defined(BRUSH_SIMPLE)
  OUT(o0, SAMPLE_LOD(Sampler_sPostInput1, IN_TEXCOORD0.xy));
#else
  OUT(o0, vec4(0.0));
#endif
}
