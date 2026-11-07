// Each channel of the first map scrolls and scales on its own around its own pivot;
// the second map lays over them by its alpha.
vec2 channelUv(vec2 uv, float offset, float scale, vec2 pivot) {
  return (uv + offset - pivot) * scale + pivot;
}

void surface(SurfaceIn s, inout SurfaceOut o) {
  vec3 channels = vec3(
      TEX(0), channelUv(s.uv0, MATERIAL_BASE(2).w, MATERIAL_BASE(3).x, MATERIAL_BASE(8).zw)).x,
      TEX(0), channelUv(s.uv0, MATERIAL_BASE(3).y, MATERIAL_BASE(3).z, MATERIAL_BASE(9).xy)).y,
      TEX(0), channelUv(s.uv0, MATERIAL_BASE(3).w, MATERIAL_BASE(4).x, MATERIAL_BASE(9).zw)).z);
  vec4 over = TEX(1), s.uv1);
  o.albedo = mix(channels, over.rgb, clamp(over.a * MATERIAL_BASE(10).w, 0.0, 1.0)) * MATERIAL_BASE(4).yzw;
  o.emissive = o.albedo * MATERIAL_MAIN(0).x * MATERIAL_MAIN(5).xyz;
}
