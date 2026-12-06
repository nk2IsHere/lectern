# The glTF material of a material

Each material of a slice is a glTF 2.0 material. An S2 material is the glTF material of its mesh in
`meshes/<stem>.glb`, or one of `materials/<file>.gltf` for a material prop or a mesh with no glb ([slice](slice.md)
"S2 materials"). An S1 material is the glTF material of its mesh in `meshes/<stem>.glb` or `rigs/<agent>.glb`. Its
values are standard glTF fields and KHR extensions where they fit, and the rest is in our extension `MCSM_material`.
The slicer writes them (`tools/mcsm/lib/src/slice/material_gltf.dart`, `material_values.dart`,
`d3dmesh_material_gltf.dart`, `slice_material_gltf.dart`) beside the records that the player reads today:
`MCSM_telltale_material`, `extras.material` and `extras.telltale` for S2 ([materials](../s2/materials.md) "In a
slice"), `extras.telltale` and `extras.textures` for S1. The design is in the
[one shader set design](../../superpowers/specs/2026-12-03-one-shader-set-design.md) "Materials in glTF".
[LOCAL material_gltf.dart]

## Standard and custom surfaces

A material is drawn by the standard surface (`packages/mcsm_convert/lib/effects/standard_surface.glsl`) when
`standardFields` maps its generated surface to the standard fields, with `surface` set to `standard`. Its values are
then the glTF fields of the table below, computed once from the material's buffers as the renderer fills them
(`materialBuffers`) with no agent keys, pre-shader results included.

Any other material has a custom surface, `surfaces/<hash>.glsl`, whose name is the first 16 hex digits of the SHA-256
of its text with the hash left out. The file declares the parameter block `Material_<hash>`, a `uniform sampler2D`
per texture role and the functions `surface_<hash>` and, with a normal map, `surfaceNormal_<hash>`. The pre-shaders
become `values_<hash>()`, which computes them from the block's members and `Object.sObjectMaterialTime` and which the
two functions call first. The functions `uv_<hash>` and `uv1_<hash>`, `vec4 uv_<hash>(vec2 inTexcoord0, vec2
inTexcoord1, vec2 inTexcoord2, vec4 inColor)` over the vertex's UV sets 0 to 2 and its colour, are the Mesh vertex
stage's TEXCOORD0 and TEXCOORD1, which the surface reads as `s.uv0` and `s.uv1` and as `s.vertexData`. Their
coordinates are often the material's own, such as UV set 1 in place of 0 or a transform of the block's members,
and they read the instance's UV transforms (`Instance.sTexCoordTransform0` to 2) and the scene's time as the shipped
stage does. `MCSM_material.parameters` holds the block's values by member name and
`MCSM_material.textures` its textures by sampler name. The glTF fields of a custom material are those a viewer needs:
the diffuse texture as `baseColorTexture` and `alphaMode` by its blend mode. A material whose program has no
generated surface keeps its translated program and has `surface` set to `translated`.

A standard field that a parameter with a runtime name feeds is computed by the material's values function, given
by `values` as `function`, `surfaces/<hash>.glsl#values_<hash>`, with the `fields` it sets. The file declares the
parameter block `Material_<hash>` with the members that those fields read, a global `<field>_<hash>` of type `float`
or `vec3` per field and `void values_<hash>()`, which computes the Mesh body's pre-shaders that the fields read from
the members and `Object.sObjectMaterialTime` and sets the globals. `parameters` holds the members' values and
`runtime` their agent properties. The glTF field of a computed field holds the result of the material's own values.
The fields are the standard surface's values, with their glTF fields:

| Value | glTF field |
|---|---|
| `baseColorFactor`, `opacity` | `baseColorFactor` and its alpha |
| `alphaCutoff` | `alphaCutoff`, or `MCSM_material.alphaCutoff` for a blended material |
| `normalScale` | `normalTexture.scale` |
| `specularFactor` | `KHR_materials_specular` `specularColorFactor` |
| `gloss` | `gloss` |
| `emissiveFactor` | `emissiveFactor` with `KHR_materials_emissive_strength` |
| `environmentFactor` | `environment.intensity` |
| `glow` | `glow.factor` |
| `lobePower` | `lobePower` |

| Standard field | glTF |
|---|---|
| Base colour texture, its UV set and affine transform | `pbrMetallicRoughness.baseColorTexture` with `texCoord` and `KHR_texture_transform` |
| Base colour factor and opacity | `baseColorFactor`; with no base texture and no factor the colour is black |
| Blended alpha, alpha test | `alphaMode` `BLEND` or `MASK`, `alphaCutoff`; the test discards an alpha at or below the cutoff |
| Normal map and its scale | `normalTexture` with `scale`; the normal is in alpha, blue and green, `swizzle` `wzy` |
| Specular map and colour | `KHR_materials_specular` `specularColorTexture` and `specularColorFactor`; a map read as its red channel has `swizzle` `xxx` |
| Gloss | `roughnessFactor` as 1 − gloss, at least 0.02, for a viewer; the exact gloss in `gloss` |
| Emissive texture and colour | `emissiveTexture`, `emissiveFactor` and `KHR_materials_emissive_strength` above 1 |
| Unlit | `KHR_materials_unlit`; the colour is the base colour |
| Cloth | `KHR_materials_sheen` from the specular colour and roughness, for a viewer; the sheen's lobe power that the main pass's programs read as `lobePower` |
| Sphere map, its intensity and mask | `environment` |
| Glow | `glow` |
| No tint by the object's colour, a normalised normal | `untinted`, `normalized` |

A texture input of the material that holds no texture samples transparent black in the exe ([materials](../s2/materials.md)
"Empty texture inputs"). Its glTF texture info is left out and its field is listed in `emptyTextures`. The renderer
reads an empty normal, specular or emissive field as a texture field that samples that black at the first UV set, which
makes its coordinates irrelevant, and an empty normal map's scale is `normalScale`. A value that
glTF cannot hold, such as a colour above 1, a negative colour or an emissive colour whose strength does not give it
back in float32, has its glTF field clamped and the exact value under `exact` by the glTF field's name.

A texture is a glTF texture of the document, with its image at `../textures/<stem>.png` and a sampler from the
texture's sampler state: bits 0–3 and 4–7 the wrap of U and V, 0 and 2 clamping, bit 8 linear filtering with mip
maps. glTF has no border mode, and a border clamps.

## Agents' values

`conversions` gives, for each member that an agent's value overrides, the conversion that the renderer gives that
value on its way to the material's buffers, as it gives the material's own value in `parameters`: `gamma` raises
the first three scalars of a colour stored in gamma space to 2.2 (the parameter's flag bit 0) and `power` scales a
specular power by log2 10 (property type 2) ([materials](../s2/materials.md) "Parameter values"). A member without an
entry takes the agent's value as it is. [LOCAL material_gltf.dart]

## Vertex functions

A material whose depth programs move its vertices, by an offset of its own added to the world position or by a wave,
has a vertex function, given by `vertex` as `surfaces/<hash>.glsl#vertex_<hash>`. The depth passes pre-Z, G-buffer
and shadow share the CRC of these programs ([shaders](../s2/shaders.md)). The writer takes the vertex stage of the
first of them that the slice has at the plain key. The file declares the parameter block `Material_<hash>` with the
members that the position reads by the parameters' names and `vec3 vertex_<hash>(vec4 inPosition, vec3 inNormal,
vec4 inColor)`. It returns the world position from the vertex's position, normal and colour in the steps of the
translated stage, with the blocks `Instance`, `Object`, `Camera` and `Scene` under the exe's names and the
pre-shaders that the position reads as local values. `parameters` holds the members' values, `runtime` their agent
properties and `conversions` their conversions, as for a values function. Ep201's moving materials add a world offset of
the material's or sway the vertex by the material's wave with the scene's material time, the normal and the vertex
colour. Where the slice has the depth programs at the skinned key, the file also holds `vec3
vertexSkinned_<hash>(vec3 inWorld, vec3 inNormal, vec4 inColor)`, the steps of that stage from the world position that
the frame's skinning gives, such as the menus' offset of a custom surface added to it. A material whose world position
reads none of its values and no time has no vertex function. A block read of its depth programs' vertex stage is
then the base texture's transform. [LOCAL material_vertex.dart]

`alphaFromVertexColor` is `true` where the alpha test of the depth programs multiplies the base alpha by the vertex
colour's alpha: the pixel stage tests the alpha of a varying that the vertex stage fills from the vertex colour.
In Ep201 only the custom surfaces of SceneGBuffer CRC `9f6fcda45d7dab5c` have it; the main pass adds the vertex colour
as light and does not read its alpha. [LOCAL material_vertex.dart]

## Draw switches

Every material, standard, custom or translated, carries the switches of its draw as the renderer reads them from its
property chain. `doubleSided` is `Material - Double Sided`. `rimLight` is `true` where `Material - Light Rim Enable`
is, which allows the rim light's feature in its program. `twoSidedLighting` is `true` where the main pass's programs
of the material's blend class flip the normal of a back face, the shipped stage reading the face's side; in Ep201 these
are the 950 standard materials of light model `phong` with a diffuse surface. `visible` is `false` where `Material - Visible` is and such a
batch does not draw. `shadowCast` is `false` where `Material - Shadow Cast Enable` is and such a material does not put
its agent among the key light's casters. `glow` is present exactly where the compiled material may write the glow
target (channel bit 9 or a glow intensity parameter, [shaders](../s2/shaders.md)), which picks the program with that
target. Its members are the standard surface's glow and are empty for any other surface. [LOCAL material_gltf.dart]

## Texture swizzles

A texture info may carry `extensions.MCSM_material.swizzle`, the channels that the field reads in place of red, green
and blue, as a GLSL swizzle of the texture's value. The normal maps of S2 hold the normal's x, y and z in alpha, blue
and green, `wzy`, and keep the specular mask in red. A plain glTF viewer reads red, green and blue and draws such a
normal map wrong; a viewer that knows the extension reads the swizzle.

## Moved texture transforms

A UV transform that agents' properties move gives its parts in `extensions.MCSM_material.transform` of the texture
info. The exe makes the transform from thirteen parts, `Move U` to `Rotate`, each read from the agent under its runtime
name and else from the material's own properties ([materials](../s2/materials.md) "UV transforms"). `parts` holds the
material's own value of each part that it sets and `runtime` the agent property of each part that one overrides. The
renderer makes the transform again from the parts once any part has a value. While none has, the field keeps its
`KHR_texture_transform`, which holds the transform of the material's own values. The writer gives the field only where
the coordinates read the six scalars of the transform as the exe writes them. A custom surface or a vertex function
holds a moved transform's six scalars in two members, its first four and its last two, and `transforms` gives each
such member by name with the transform's `parts`, `runtime` and `half`, 0 or 1. [LOCAL material_gltf.dart]

## Lighting models

`lightingModel` is the material's `Material - Light Model` by name, from the exe's twelve light models
[formats/s2/shaders.md]: `unlit`, `vertexLit`, `diffuse`, `phong`, `phongGloss`, `toon`, `pbs`, `pbs2`, `cloth`, `hair`,
`skin` and `hybridCloth`. The exe's names of 7 to 11 are not traced: the exe holds eleven names, with Physically
Based Shading, Hair, Cloth, Skin and Hybrid Cloth after Toon, and its table of excluded features has twelve rows.
[INF the names of models 7 to 11] `shading` is the standard surface's lighting switch: `unlit`, `diffuse`,
`specular`, `cloth` or `water`.

## Blend modes

`blend` names a blend mode that `alphaMode` does not express, from the exe's table
([materials](../telltale/visual/materials.md) "Blend states"): `default` (−1), `alphaAlphaTest` (2), `inverseAlphaTest` (4), `add`
(5), `multiply` (6), `inverseMultiply` (7), `alphaAdd` (8), `alphaSubtract` (9), `alphaInverseAlphaTest` (10),
`addAlphaTest` (11), `addInverseAlphaTest` (12), `multiplyAlphaTest` (13) and `multiplyInverseAlphaTest` (14). Normal is
opaque, alpha is `BLEND` and alpha test is `MASK`. The mode is the material's `Material - Blend Mode`; an instance's
own blend mode and a legacy material's agent key override it at run time. The legacy key is `runtime.blend`.

## Runtime overrides

`runtime` gives, for each field, block member or texture role that a parameter or texture with a runtime name feeds,
the agent property that overrides it ([materials](../s2/materials.md) "Runtime properties"). A plain field that
several such parameters feed lists them. A field of the values function has no entry of its own: its members have
them. `visible` and `shadowCast` give the agent properties of the two switches and `blend` the legacy blend key. A
name is the key's name where the slice knows it, else its 16 hex digits.

## D3DMesh materials

An S1 material takes its fields from S1's material classification (`TtMaterial`), which the renderer reads from the
same glb. `effect` is `mesh_four_lights`, `surface` is `standard` and `lightingModel` is `phong` for a material with a
specular colour above black and `diffuse` for any other, with `shading` `specular` or `diffuse`.

| T3MeshMaterial | glTF |
|---|---|
| Diffuse texture | `baseColorTexture`, as the converter writes it |
| `mDiffuseColor` | `baseColorFactor` |
| `mAlphaMode` | `alphaMode` as the converter writes it, and `blend` for the modes that `alphaMode` lacks |
| Normal map (slot 2) on a mesh with tangents | `normalTexture` with `scale` `mfBumpHeight × 2.6` and `swizzle` `zwy`: the tangent's weight is in blue, the bitangent's in alpha and the normal's in green ([shading](../telltale/visual/shading.md) "Normal maps") |
| `mSpecularColor`, `mSpecularPower`, `mfReflectivity` | `KHR_materials_specular` `specularColorFactor` and `specularFactor`, `lobePower` as `mSpecularPower / 4`, `roughnessFactor` as √(2 / (lobePower + 2)) for a viewer |
| Environment map (slot 3), `mfReflectivity` | `environment` with the map, the reflectivity as `intensity` and the mask of the map's alpha at the diffuse UV; left out with a normal map, as the exe draws only the normal map |
| Emissive map (slot 11) | `emissiveTexture` with `emissiveFactor` 1 and `KHR_materials_emissive_strength` 2 ([materials](../telltale/visual/materials.md)) |
| `mGlowIntensity` above 0 | `glow.factor` |
| Detail map (slot 4) with its UV set | `textures.detail` with `texCoord` |
| Toon outline (flags bit 21) | `outline` with `size`, `color`, `invertColor`, `minZSize` and `maxZSize` |

The lightmap and its UV set stay in `extras.textures` and the mesh's `extras.uvSets`. The agent keys that S1's draw
reads, such as `Render Diffuse Color` and the texture instances' keys, belong to the agent and are not material
fields.

## Schema

The schema of `MCSM_material` on a glTF material, as JSON Schema 2020-12:

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "MCSM_material.schema.json",
  "title": "MCSM_material glTF material extension",
  "type": "object",
  "required": ["effect", "surface", "lightingModel"],
  "additionalProperties": false,
  "$defs": {
    "vec3": {"type": "array", "items": {"type": "number"}, "minItems": 3, "maxItems": 3},
    "transform": {
      "type": "object",
      "additionalProperties": false,
      "properties": {
        "offset": {"type": "array", "items": {"type": "number"}, "minItems": 2, "maxItems": 2},
        "rotation": {"type": "number"},
        "scale": {"type": "array", "items": {"type": "number"}, "minItems": 2, "maxItems": 2}
      }
    },
    "textureInfo": {
      "type": "object",
      "required": ["index"],
      "properties": {
        "index": {"type": "integer", "minimum": 0},
        "texCoord": {"type": "integer", "minimum": 0},
        "extensions": {"type": "object"}
      }
    },
    "property": {"type": "string"}
  },
  "properties": {
    "effect": {"enum": ["mesh_clustered", "mesh_four_lights"]},
    "surface": {
      "type": "string",
      "pattern": "^(standard|translated|surfaces/[0-9a-f]{16}\\.glsl#surface_[0-9a-f]{16})$"
    },
    "lightingModel": {
      "enum": ["unlit", "vertexLit", "diffuse", "phong", "phongGloss", "toon", "pbs", "pbs2", "cloth", "hair",
        "skin", "hybridCloth"]
    },
    "shading": {"enum": ["unlit", "diffuse", "specular", "cloth", "water"]},
    "blend": {
      "enum": ["default", "alphaAlphaTest", "inverseAlphaTest", "add", "multiply", "inverseMultiply", "alphaAdd",
        "alphaSubtract", "alphaInverseAlphaTest", "addAlphaTest", "addInverseAlphaTest", "multiplyAlphaTest",
        "multiplyInverseAlphaTest"]
    },
    "lightGroup": {"type": "string", "pattern": "^[0-9a-f]{16}$"},
    "alphaCutoff": {"type": "number"},
    "alphaFromBase": {"const": false},
    "rimLight": {"const": true},
    "twoSidedLighting": {"const": true},
    "visible": {"const": false},
    "shadowCast": {"const": false},
    "gloss": {"oneOf": [{"type": "number"}, {"const": "specularRed"}]},
    "lobePower": {"type": "number"},
    "normalScale": {"type": "number"},
    "alphaFromVertexColor": {"const": true},
    "vertex": {"type": "string", "pattern": "^surfaces/[0-9a-f]{16}\\.glsl#vertex_[0-9a-f]{16}$"},
    "conversions": {"type": "object", "additionalProperties": {"enum": ["gamma", "power"]}},
    "untinted": {"const": true},
    "normalized": {"const": true},
    "environment": {
      "type": "object",
      "required": ["intensity"],
      "additionalProperties": false,
      "properties": {
        "texture": {"$ref": "#/$defs/textureInfo"},
        "intensity": {"type": "number"},
        "mask": {
          "type": "object",
          "additionalProperties": false,
          "properties": {
            "sphere": {"const": true},
            "texCoord": {"type": "integer", "minimum": 0},
            "transform": {"$ref": "#/$defs/transform"}
          }
        },
        "emissive": {"const": true}
      }
    },
    "glow": {
      "type": "object",
      "additionalProperties": false,
      "properties": {
        "factor": {"type": "number"},
        "emissive": {"const": true},
        "alpha": {"const": true}
      }
    },
    "outline": {
      "type": "object",
      "additionalProperties": false,
      "properties": {
        "size": {"type": "number"},
        "color": {"type": "array", "items": {"type": "number"}, "minItems": 4, "maxItems": 4},
        "invertColor": {"type": "array", "items": {"type": "number"}, "minItems": 4, "maxItems": 4},
        "minZSize": {"type": "number"},
        "maxZSize": {"type": "number"}
      }
    },
    "values": {
      "type": "object",
      "required": ["function", "fields"],
      "additionalProperties": false,
      "properties": {
        "function": {"type": "string", "pattern": "^surfaces/[0-9a-f]{16}\\.glsl#values_[0-9a-f]{16}$"},
        "fields": {
          "type": "array",
          "minItems": 1,
          "uniqueItems": true,
          "items": {
            "enum": ["baseColorFactor", "opacity", "alphaCutoff", "normalScale", "specularFactor", "gloss",
              "emissiveFactor", "environmentFactor", "glow", "lobePower"]
          }
        }
      }
    },
    "flags": {
      "type": "array",
      "items": {"enum": ["specular", "sheen", "dielectric", "unlit", "untinted", "reflects", "normal"]}
    },
    "parameters": {
      "type": "object",
      "additionalProperties": {
        "oneOf": [
          {"type": "number"},
          {"type": "array", "items": {"type": "number"}, "minItems": 2, "maxItems": 4}
        ]
      }
    },
    "textures": {"type": "object", "additionalProperties": {"$ref": "#/$defs/textureInfo"}},
    "emptyTextures": {"type": "array", "items": {"type": "string"}, "uniqueItems": true},
    "transforms": {
      "type": "object",
      "additionalProperties": {
        "type": "object",
        "required": ["runtime", "half"],
        "additionalProperties": false,
        "properties": {
          "parts": {"type": "object", "additionalProperties": {"type": "number"}},
          "runtime": {"type": "object", "minProperties": 1, "additionalProperties": {"type": "string"}},
          "half": {"enum": [0, 1]}
        }
      }
    },
    "exact": {
      "type": "object",
      "additionalProperties": false,
      "properties": {
        "baseColorFactor": {"type": "array", "items": {"type": "number"}, "minItems": 4, "maxItems": 4},
        "specularColorFactor": {"$ref": "#/$defs/vec3"},
        "emissiveFactor": {"$ref": "#/$defs/vec3"},
        "alphaCutoff": {"type": "number"}
      }
    },
    "runtime": {
      "type": "object",
      "additionalProperties": {
        "oneOf": [
          {"$ref": "#/$defs/property"},
          {"type": "array", "items": {"$ref": "#/$defs/property"}, "minItems": 2}
        ]
      }
    }
  }
}
```

On a texture info the extension holds the swizzle and the moved transform:

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "MCSM_material.textureInfo.schema.json",
  "type": "object",
  "minProperties": 1,
  "additionalProperties": false,
  "$defs": {
    "part": {
      "enum": ["Move U", "Move V", "Scale U", "Scale V", "Scale Origin U", "Scale Origin V", "Shear U", "Shear V",
        "Shear Origin U", "Shear Origin V", "Rotate Origin U", "Rotate Origin V", "Rotate"]
    }
  },
  "properties": {
    "swizzle": {"type": "string", "pattern": "^[xyzw]{3}$"},
    "transform": {
      "type": "object",
      "required": ["runtime"],
      "additionalProperties": false,
      "properties": {
        "parts": {
          "type": "object",
          "propertyNames": {"$ref": "#/$defs/part"},
          "additionalProperties": {"type": "number"}
        },
        "runtime": {
          "type": "object",
          "minProperties": 1,
          "propertyNames": {"$ref": "#/$defs/part"},
          "additionalProperties": {"type": "string"}
        }
      }
    }
  }
}
```
