// The standard block holds the values of a material that the standard surface
// draws, filled by mcsm_look's standardBlock from its glTF description and
// its values function, whose layout a test keeps equal to this one. The
// block has the exe's name BufferMaterialBase. The pulled passes pack a
// draw's block of that name into their material rows. A transform's rows
// are (a, d, b, e) and (c, f) of u' = a u + b v + c and v' = d u + e v + f,
// in the order of the exe's terms.
struct StandardValues {
  vec4 baseColor;
  vec4 specular;
  vec4 emissive;
  vec4 scalars;
  uvec4 bits;
  vec4 transforms[10];
};

#if PULLED
StandardValues Standard;
layout(std430) readonly buffer RawPulledMaterials { uvec4 data[]; } pulledMaterials;
// The material row [row] of the pulled passes as the block.
void loadStandard(uint row) {
  Standard.baseColor = uintBitsToFloat(pulledMaterials.data[row]);
  Standard.specular = uintBitsToFloat(pulledMaterials.data[row + 1u]);
  Standard.emissive = uintBitsToFloat(pulledMaterials.data[row + 2u]);
  Standard.scalars = uintBitsToFloat(pulledMaterials.data[row + 3u]);
  Standard.bits = pulledMaterials.data[row + 4u];
  for (uint i = 0u; i < 10u; i++) {
    Standard.transforms[i] = uintBitsToFloat(pulledMaterials.data[row + 5u + i]);
  }
}

// The values and bits of the material row [row], without the transforms,
// which a pixel stage does not read.
void loadStandardValues(uint row) {
  Standard.baseColor = uintBitsToFloat(pulledMaterials.data[row]);
  Standard.specular = uintBitsToFloat(pulledMaterials.data[row + 1u]);
  Standard.emissive = uintBitsToFloat(pulledMaterials.data[row + 2u]);
  Standard.scalars = uintBitsToFloat(pulledMaterials.data[row + 3u]);
  Standard.bits = pulledMaterials.data[row + 4u];
}
#else
uniform BufferMaterialBase {
  vec4 baseColor;
  vec4 specular;
  vec4 emissive;
  vec4 scalars;
  uvec4 bits;
  vec4 transforms[10];
} Standard;
#endif

// The fields of bits.x, as standardBlock sets them.
const uint STANDARD_BASE = 1u;
const uint STANDARD_ALPHA_BASE = 2u;
const uint STANDARD_ALPHA_TEST = 4u;
const uint STANDARD_ALPHA_BLEND = 8u;
const uint STANDARD_NORMAL = 16u;
const uint STANDARD_SPECULAR = 32u;
const uint STANDARD_SPECULAR_RED = 64u;
const uint STANDARD_GLOSS = 128u;
const uint STANDARD_GLOSS_RED = 256u;
const uint STANDARD_EMISSIVE = 512u;
const uint STANDARD_ENVIRONMENT = 1024u;
const uint STANDARD_ENVIRONMENT_MASK = 2048u;
const uint STANDARD_ENVIRONMENT_EMISSIVE = 4096u;
const uint STANDARD_GLOW = 8192u;
const uint STANDARD_GLOW_EMISSIVE = 16384u;
const uint STANDARD_GLOW_ALPHA = 32768u;
const uint STANDARD_UNTINTED = 65536u;
const uint STANDARD_NORMALIZED = 131072u;
// The first bit of the transforms' presence, one per texture field.
const uint STANDARD_TRANSFORMED = 262144u;
// The environment's mask at the sphere map's coordinates.
const uint STANDARD_ENVIRONMENT_SPHERE_MASK = 8388608u;

// The draw's bits of bits.z, as standardBlock sets them: the coordinate
// slot of each texture field from bit 0, set for the second slot, and the
// shipped program's interface. bits.w holds the field whose coordinates
// fill each slot, four bits a slot, 15 for none.
const uint STANDARD_TWO_SIDED = 256u;
const uint STANDARD_NO_CLAMP = 512u;
const uint STANDARD_HBAO = 1024u;
const uint STANDARD_ALPHA_LAYER = 2048u;

// The texture fields by index.
const int STANDARD_FIELD_BASE = 0;
const int STANDARD_FIELD_NORMAL = 1;
const int STANDARD_FIELD_SPECULAR = 2;
const int STANDARD_FIELD_EMISSIVE = 3;
const int STANDARD_FIELD_MASK = 4;

bool standardHas(uint field) {
  return (Standard.bits.x & field) != 0u;
}

bool standardDraws(uint bit) {
  return (Standard.bits.z & bit) != 0u;
}

// The UV set of texture field [field], 0 or 1.
uint standardSet(int field) {
  return (Standard.bits.y >> uint(field * 2)) & 3u;
}

// Coordinates [uv] of texture field [field] through its transform.
vec2 standardUv(int field, vec2 uv) {
  if ((Standard.bits.x & (STANDARD_TRANSFORMED << uint(field))) == 0u) return uv;
  vec4 m = uv.xxyy * Standard.transforms[field * 2];
  return (m.zw + m.xy) + Standard.transforms[field * 2 + 1].xy;
}
