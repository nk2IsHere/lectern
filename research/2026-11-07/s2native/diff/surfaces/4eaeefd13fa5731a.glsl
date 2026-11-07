// Tinted diffuse with a glow value.
void surface(SurfaceIn s, inout SurfaceOut o) {
  o.albedo = TEX(0), s.uv0).rgb * MATERIAL_BASE(1).xyz;
  o.glow = MATERIAL_MAIN(1).z;
}
