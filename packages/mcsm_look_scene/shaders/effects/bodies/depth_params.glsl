// The members of a TtMesh material's MaterialParams that S1's caster and
// occlusion passes read, from the material table of the pulled pass at the
// material's offset (vPulledMaterial.x): members 0, 1, 7 and 39 to 42 in
// the order of four_lights_params.glsl. PULL_DEPTH_PARAMS() reads them.
struct PulledDepthParams {
  vec4 mode;           // z: 1 alpha test, 2 that gives way
                       // to the camera (clear_way.glsl), w: 1 vertex colour
  vec4 lm;             // y: alpha ref, z: vertex alpha
  vec4 uv_xform;       // xy scale, zw move (the diffuse texture's keys)
  vec4 uv_rot;         // the rotation of the same coordinates
  vec4 shadow;         // x: 1 = the buffer is drawn, y: 1 = receives a
                       // shadow light, 2 = only projectors, z: the first
                       // light's Light Intensity, w: doublesided
  vec4 shadow_light;   // xyz: toward the light (Telltale frame)
  vec4 shadow_screen;  // xy: 20 / screen size, z: tile texels (1024),
                       // w: the projectors received (bit i = projector i)
                       // + 256 × the shadow lights received (bit k =
                       // light k)
};
PulledDepthParams material_params;

#define PULL_DEPTH_PARAMS() \
  material_params.mode = uintBitsToFloat(pulledMaterials.data[vPulledMaterial.x + 0u]); \
  material_params.lm = uintBitsToFloat(pulledMaterials.data[vPulledMaterial.x + 1u]); \
  material_params.uv_xform = uintBitsToFloat(pulledMaterials.data[vPulledMaterial.x + 7u]); \
  material_params.uv_rot = uintBitsToFloat(pulledMaterials.data[vPulledMaterial.x + 39u]); \
  material_params.shadow = uintBitsToFloat(pulledMaterials.data[vPulledMaterial.x + 40u]); \
  material_params.shadow_light = uintBitsToFloat(pulledMaterials.data[vPulledMaterial.x + 41u]); \
  material_params.shadow_screen = uintBitsToFloat(pulledMaterials.data[vPulledMaterial.x + 42u])
