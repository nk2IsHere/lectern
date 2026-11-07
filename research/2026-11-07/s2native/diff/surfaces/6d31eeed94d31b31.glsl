#define SURFACE_REFLECTS
// Diffuse plus a sphere-mapped environment.
void surface(SurfaceIn s, inout SurfaceOut o) {
  o.albedo = MATERIAL_BASE(0).x * TEX(4), s.sphere).rgb + TEX(3), s.uv0).rgb;
  o.emissive = MATERIAL_MAIN(1).xyz;
}
