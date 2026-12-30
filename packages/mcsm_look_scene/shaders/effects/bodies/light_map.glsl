// The texel of a set's light map at the pixel. The set of a mesh that is made
// while the game runs has no map, and misc.x 2 gives it the value of a map whose
// texels are all alike, in the row of the detail map, which it lacks. The includer
// has the material's rows, its textures and the coordinates of the mesh.

// The share of the light on the ground that each side of a block gets there, as
// the maps of a scene have less on walls than on floors. Minecraft shades a block
// by the same shares.
float blockSideLight(vec3 side) {
  vec3 w = side * side;
  return dot(w, vec3(0.6, side.y > 0.0 ? 1.0 : 0.5, 0.8)) / max(w.x + w.y + w.z, 1e-6);
}

bool lightMapIsColor() { return materialRow(M_MISC).x > 1.5; }

vec4 lightMapTexel() {
  // The programs square a texel, thus the share goes in as its root.
  if (lightMapIsColor()) {
    return vec4(materialRow(M_DETAIL_XFORM).rgb * sqrt(blockSideLight(TtFrame(GetWorldNormal()))), 1.0);
  }
  return lightTexel(materialRow(M_MISC).x > 0.5 ? GetUV1() : GetUV0());
}
