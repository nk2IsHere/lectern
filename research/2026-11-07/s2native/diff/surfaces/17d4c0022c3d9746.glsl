#define SURFACE_REFLECTS
// Alpha-tested diffuse plus a sphere-mapped environment.
void surface(SurfaceIn s, inout SurfaceOut o) {
  vec4 d = TEX(0), s.uv0);
  if (0.0 >= d.a - MATERIAL_BASE(0).x) discard;
  o.albedo = MATERIAL_BASE(2).x * TEX(3), s.sphere).rgb + d.rgb;
  o.emissive = MATERIAL_MAIN(0).yzw;
}
