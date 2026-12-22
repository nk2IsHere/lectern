// The water of a look (mcsm_look's water_effect.dart, whose order a test keeps
// equal). The game's water surfaces hold the same values at other places of
// their block.
uniform BufferWater {
  // The word of each value of the material in its block, 255 for a value that
  // the surface does not have. x to w of the rows in turn
  // the speed of the flow, the speed, the weight and the transform of the
  // first layer of waves,
  uvec4 first;
  // the same of the second layer, whose x is the tile of both layers,
  uvec4 second;
  // the offsets of the two transforms, the transform of the colour's texture
  // and its offset,
  uvec4 third;
  // the distance that calms the waves, the least and the most alpha and the
  // power between them,
  uvec4 fourth;
  // the colour and its own light.
  uvec4 fifth;
  // x the way of the light in units of length after which the water hides
  // most of its ground, y the strength of the waves, z of the refraction, w
  // the size of the look's own waves
  vec4 look;
  // x the roughness of the texels, y the share of the texture that shows on
  // the water, z the brightness of deep water, w the strength of the glitter
  vec4 more;
} Water;

uniform BufferMaterialMain { uvec4 data[16]; } Library;

float waterValue(uint at, float missing) {
  return at == 255u ? missing : uintBitsToFloat(Library.data[at >> 2u][at & 3u]);
}
vec2 waterPair(uint at) {
  return at == 255u ? vec2(0.0) : vec2(waterValue(at, 0.0), waterValue(at + 1u, 0.0));
}
vec3 waterColour(uint at) {
  return at == 255u ? vec3(0.0) : vec3(waterPair(at), waterValue(at + 2u, 0.0));
}
vec4 waterRow(uint at) {
  return at == 255u ? vec4(1.0, 0.0, 0.0, 1.0) : vec4(waterPair(at), waterPair(at + 2u));
}
