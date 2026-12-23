#include "bodies/lamp_beam.glsl"

// The light of a glowing column with the direction row [row], whose middle is
// at [middle]. The row has the way to its upper end in xyz, and one over its
// reach and its strength in w. The place is the middle of a cell, which gives a
// texel one shade.
void litBeam(uvec4 row, uvec4 colours, vec3 middle, LitMaterial m, LitGrid g, LitCells cells, vec3 position, vec3 toEye,
             inout LitSum sum) {
  vec3 way = uintBitsToFloat(row.xyz);
  vec2 reach = unpackHalf2x16(row.w);
  vec3 place = cells.count > 1 ? position : litPlace(g, cells, position, 0);
  vec3 toLight = beamPoint(middle - way, 2.0 * way, place, m.side) - place;
  float away = max(length(toLight), 0.001), left = 1.0 - away * reach.x;
  if (left <= 0.0) return;
  vec3 l = toLight / away, colour = unpackUnorm4x8(colours.x).rgb;
  vec3 light = colour * colour * (reach.y * left * left * Scene.lookLight.y);
  sum.diffuse += m.diffuse * light * clamp(dot(l, m.diffuseNormal), 0.0, 1.0);
  sum.specular += litHighlight(m, toEye, l) * light * (0.12 * Scene.lookHorizon.w);
}
