#define SURFACE_REFLECTS
// Tinted diffuse; the environment map lights up as emissive.
void surface(SurfaceIn s, inout SurfaceOut o) {
  o.albedo = TEX(3), s.uv0).rgb * MATERIAL_BASE(0).xyz;
  o.emissive = MATERIAL_MAIN(0).y * TEX(4), s.sphere).rgb + MATERIAL_MAIN(1).xyz;
}
