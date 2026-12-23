// The moving texture of a custom surface that is otherwise a standard one, by
// a bit of the draw word (mcsm_look's standard_form.dart, whose bits a test
// keeps equal). It has the role, the transform and the colour of the specular
// map, which the look's light does not read there. The rows of the
// environment's mask hold its numbers.
const uint LIT_CAUSTICS = 4096u;
const uint LIT_SHIMMER = 8192u;

vec4 litMovingTexel(vec2 at, vec2 dx, vec2 dy) {
#if PULLED
  float layer = float(pulledMaterials.data[pulledMaterial.y][2]);
  return textureGrad(sampler2DArray(Sampler_sMaterialInput2, Sampler_sMaterialInput2_S), vec3(at, layer), dx, dy);
#else
  return textureGrad(sampler2D(Sampler_sMaterialInput2, Sampler_sMaterialInput2_S), at, dx, dy);
#endif
}

// Adds the light of the moving texture at [position] to the surface's own.
void litMoving(SurfaceIn s, vec3 position, inout SurfaceOut m) {
  if (!standardDraws(LIT_CAUSTICS | LIT_SHIMMER)) return;
  vec2 at = standardCoordinates(s, STANDARD_FIELD_SPECULAR);
  vec4 first = standardTransform(2 * STANDARD_FIELD_MASK), second = standardTransform(2 * STANDARD_FIELD_MASK + 1);
  vec3 colour = Standard.specular.xyz;
  vec2 dx = dFdx(at), dy = dFdy(at);
  if (standardDraws(LIT_SHIMMER)) {
    // first holds the speed and the shares of the glow without and with the
    // colour.
    float t = litMovingTexel(vec2(Scene.sMaterialSceneTime * first.x - at.x, at.y), dx, dy).w;
    t *= t;
    t *= t;
    m.emissive += colour * t;
    m.glow += t * (first.y + first.z * dot(colour, vec3(0.3, 0.59, 0.11)));
    return;
  }
  // The look's own web of light takes the place of the painted one in a scene
  // under water.
  if (Scene.lookCaustics >> 24u != 0u) return;
  // An atlas of six by six images. first holds the height and the way upwards
  // at which they end with the share of that end, and the share of the end by
  // the distance, which second starts with. The images per second follow.
  float image = floor(Scene.sMaterialSceneTime * second.y);
  vec2 cell = vec2(image, floor(image / 6.0));
  float high = clamp(1.0 - (position.y - first.x) / first.y, 0.0, 1.0);
  float far = clamp(1.0 - length(position - Camera.sCameraPosition) / second.x, 0.0, 1.0);
  float share = mix(1.0, high, clamp(first.z, 0.0, 1.0)) * mix(1.0, far, clamp(first.w, 0.0, 1.0));
  m.emissive += m.albedo * litMovingTexel((fract(at) + cell) / 6.0, dx / 6.0, dy / 6.0).xyz * colour * share;
}
