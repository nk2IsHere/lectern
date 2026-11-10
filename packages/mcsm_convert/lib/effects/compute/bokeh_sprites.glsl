// Features: BOKEH_GS
// Bokeh's sprite finder: each pixel of the depth of field's input whose
// brightness stands out from its 3 × 3 neighbourhood (and from the scene),
// and which is blurred enough in the far field, appends a sprite at its
// place to the vertex buffer: six vertices of a quad, or one point for the
// geometry form. A group counts its sprites, reserves room with one atomic
// add, and when the buffer would overflow, the count is reset and nothing
// is written.
const vec2 TAP[9] = vec2[9](vec2(0.5, -1.5), vec2(-1.5, -1.5), vec2(1.5, -1.5), vec2(-1.5, 0.5), vec2(0.5, 0.5),
                            vec2(1.5, 0.5), vec2(-1.5, 1.5), vec2(0.5, 1.5), vec2(1.5, 1.5));

float luma(vec3 c) { return fma(c.z, 0.0722, fma(c.y, 0.7152, c.x * 0.2126)); }

void shaderMain() {
  uint me = gl_LocalInvocationID.y * 32u + gl_LocalInvocationID.x;
  if (me == 0u) g1[0] = 0u;
  memoryBarrierShared();
  barrier();
  vec2 domain = vec2(Post.sBokehDomainSizeX, Post.sBokehDomainSizeY);
  uvec2 limit = uvec2(max(domain, vec2(0.0)));
  bool emit = false;
  vec2 uv = vec2(0.0);
  if (!any(lessThan(limit, gl_GlobalInvocationID.xy))) {
    vec2 size = vec2(textureSize(sBufferVertexOut, 0));
    uv = vec2(gl_GlobalInvocationID.xy) / domain;
    float e = Camera.sBufferToExposedColor;
    vec3 here = textureLod(sampler2D(sBufferVertexOut, sBufferVertexOut_S), uv, 0.0).rgb * e;
    float coc = fma(textureLod(sampler2D(sBufferIndirectArgs, sBufferIndirectArgs_S), uv, 0.0).w, 2.0, -1.0);
    vec3 sum = textureLod(sampler2D(sBufferVertexOut, sBufferVertexOut_S), uv + TAP[0] / size, 0.0).rgb * e;
    for (int i = 1; i < 9; i++) {
      sum = fma(textureLod(sampler2D(sBufferVertexOut, sBufferVertexOut_S), uv + TAP[i] / size, 0.0).rgb, vec3(e), sum);
    }
    float bright = luma(here);
    float standsOut = max(bright - luma(sum * 0.11111111), 0.0);
    emit = Post.sBokehBrightnessThreshold < bright && Post.sBokehBrightnessDeltaThreshold < standsOut
        && coc < -Post.sBokehBlurThreshold;
    if (!emit) uv = vec2(0.0);
  }
#ifdef BOKEH_GS
  uint vertices = emit ? 1u : 0u;
#else
  uint vertices = emit ? 6u : 0u;
#endif
  uint mine = atomicAdd(g1[0], vertices);
  memoryBarrierShared();
  barrier();
  if (me == 0u) g0[0] = imageAtomicAdd(u0, 0, g1[0]);
  memoryBarrierShared();
  memoryBarrier();
  barrier();
  if (g1[0] + g0[0] >= uint(Post.sMaxBokehVertices)) {
    g0[0] = imageAtomicExchange(u0, 0, 0u);
    emit = false;
  }
  memoryBarrierShared();
  memoryBarrier();
  barrier();
  if (emit) {
    uint first = mine + g0[0];
    uint stride = Mesh.sMeshDstVertexStride;
    uint packed = packHalf2x16(uv);
#ifdef BOKEH_GS
    u1.d[(first * stride) >> 2u] = packed;
#else
    // The quad's corners as two triangles, their corner in half floats.
    const uint CORNER[6] = uint[6](0u, 0u, 0x3c003c00u, 0x40004000u, 0x42004200u, 0x42004200u);
    for (uint v = 0u; v < 6u; v++) {
      uint at = ((first + v) * stride) >> 2u;
      u1.d[at] = packed;
      u1.d[at + 1u] = CORNER[v];
    }
#endif
  }
}
