#define SURFACE_REFLECTS
// Glass: diffuse plus environment, with a constant opacity.
void surface(SurfaceIn s, inout SurfaceOut o) {
  o.albedo = MATERIAL_BASE(0).y * TEX(4), s.sphere).rgb + TEX(3), s.uv0).rgb;
  o.emissive = MATERIAL_MAIN(1).xyz;
  o.alpha = clamp(MATERIAL_BASE(0).x, 0.0, 1.0) * OBJECT(6).x;
}
