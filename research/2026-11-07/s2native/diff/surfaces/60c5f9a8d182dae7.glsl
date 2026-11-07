#define SURFACE_REFLECTS
// Diffuse plus a sphere-mapped environment, with the diffuse alpha.
void surface(SurfaceIn s, inout SurfaceOut o) {
  vec4 d = TEX(3), s.uv0);
  o.albedo = MATERIAL_BASE(0).x * TEX(4), s.sphere).rgb + d.rgb;
  o.emissive = MATERIAL_MAIN(1).xyz;
  o.alpha = clamp(d.a, 0.0, 1.0) * OBJECT(6).x;
}
