# The glTF material of an S2 material

Each S2 material of a slice is a glTF 2.0 material: the glTF material of its mesh in `meshes/<stem>.glb`, or one of
`materials/<file>.gltf` for a material prop or a mesh with no glb ([slice](slice.md) "S2 materials"). Its values are
standard glTF fields and KHR extensions where they fit, and the rest is in our extension `MCSM_material`. The slicer
writes them (`tools/mcsm/lib/src/slice/material_gltf.dart`, `slice_material_gltf.dart`) beside the records that the
player reads today, `MCSM_telltale_material`, `extras.material` and `extras.telltale` ([materials](../s2/materials.md)
"In a slice"). The design is in the [one shader set design](../../superpowers/specs/2026-12-03-one-shader-set-design.md)
"Materials in glTF". [LOCAL material_gltf.dart]

## Standard and custom surfaces

A material is drawn by the standard surface (`packages/mcsm_convert/lib/effects/standard_surface.glsl`) when
`standardFields` maps its generated surface to the standard fields, with `surface` set to `standard`. Its values are
then the glTF fields of the table below, computed once from the material's buffers as the renderer fills them
(`materialBuffers`) with no agent keys, pre-shader results included.

Any other material has a custom surface, `surfaces/<hash>.glsl`, whose name is the first 16 hex digits of the SHA-256
of its text with the hash left out. The file declares the parameter block `Material_<hash>`, a `uniform sampler2D`
per texture role and the functions `surface_<hash>` and, with a normal map, `surfaceNormal_<hash>`. The pre-shaders
become `values_<hash>()`, which computes them from the block's members and `Object.sObjectMaterialTime` and which the
two functions call first. `MCSM_material.parameters` holds the block's values by member name and
`MCSM_material.textures` its textures by sampler name. The glTF fields of a custom material are those a viewer needs:
the diffuse texture as `baseColorTexture` and `alphaMode` by its blend mode. A material whose program has no
generated surface keeps its translated program and has `surface` set to `translated`.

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
| Cloth | `KHR_materials_sheen` from the specular colour and roughness, for a viewer |
| Sphere map, its intensity and mask | `environment` |
| Glow | `glow` |
| No tint by the object's colour, a normalised normal | `untinted`, `normalized` |

A texture input of the material that holds no texture samples transparent black in the exe ([materials](../s2/materials.md)
"Empty texture inputs"). Its glTF texture info is left out and its field is listed in `emptyTextures`. A value that
glTF cannot hold, such as a colour above 1, a negative colour or an emissive colour whose strength does not give it
back in float32, has its glTF field clamped and the exact value under `exact` by the glTF field's name.

A texture is a glTF texture of the document, with its image at `../textures/<stem>.png` and a sampler from the
texture's sampler state: bits 0–3 and 4–7 the wrap of U and V, 0 and 2 clamping, bit 8 linear filtering with mip
maps. glTF has no border mode, and a border clamps.

## Draw switches

Every material, standard, custom or translated, carries the switches of its draw as the renderer reads them from its
property chain. `doubleSided` is `Material - Double Sided`. `rimLight` is `true` where `Material - Light Rim Enable`
is, which allows the rim light's feature in its program. `visible` is `false` where `Material - Visible` is and such a
batch does not draw. `shadowCast` is `false` where `Material - Shadow Cast Enable` is and such a material does not put
its agent among the key light's casters. `glow` is present exactly where the compiled material may write the glow
target (channel bit 9 or a glow intensity parameter, [shaders](../s2/shaders.md)), which picks the program with that
target. Its members are the standard surface's glow and are empty for any other surface. [LOCAL material_gltf.dart]

## Texture swizzles

A texture info may carry `extensions.MCSM_material.swizzle`, the channels that the field reads in place of red, green
and blue, as a GLSL swizzle of the texture's value. The normal maps of S2 hold the normal's x, y and z in alpha, blue
and green, `wzy`, and keep the specular mask in red. A plain glTF viewer reads red, green and blue and draws such a
normal map wrong; a viewer that knows the extension reads the swizzle.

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
the agent property that overrides it ([materials](../s2/materials.md) "Runtime properties"). A field that several
such parameters feed lists them. `visible` and `shadowCast` give the agent properties of the two switches and `blend`
the legacy blend key. A name is the key's name where the slice knows it, else its 16 hex digits.

A field holds the value of the material's own keys after its pre-shaders. Where a field is the result of a pre-shader
of several parameters, such as an emissive colour that is a colour times an intensity, an agent's value for one of
them changes the field through that pre-shader. The field alone cannot give the new value.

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
    "effect": {"const": "mesh_clustered"},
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
    "visible": {"const": false},
    "shadowCast": {"const": false},
    "gloss": {"oneOf": [{"type": "number"}, {"const": "specularRed"}]},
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

On a texture info the extension holds only the swizzle:

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "MCSM_material.textureInfo.schema.json",
  "type": "object",
  "required": ["swizzle"],
  "additionalProperties": false,
  "properties": {"swizzle": {"type": "string", "pattern": "^[xyzw]{3}$"}}
}
```
