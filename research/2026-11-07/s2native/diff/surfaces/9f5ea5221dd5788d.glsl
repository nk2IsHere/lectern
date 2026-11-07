#define SURFACE_REFLECTS
// Diffuse plus environment with an emissive map; the glow is the emissive's brightness.
void surface(SurfaceIn s, inout SurfaceOut o) {
  o.albedo = MATERIAL_BASE(0).x * TEX(4), s.sphere).rgb + TEX(3), s.uv0).rgb;
  o.emissive = TEX(2), s.uv0).rgb * MATERIAL_MAIN(1).xyz;
  o.glow = dot(o.emissive, vec3(0.3, 0.59, 0.11));
}
