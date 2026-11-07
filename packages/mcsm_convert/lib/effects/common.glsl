// What every effect reads through: samplers and material buffers by name,
// defined per shader by the slicer as <Name>_S and <Name>_B.
#define MATERIAL_BASE(i) uintBitsToFloat(BufferMaterialBase_B.data[i])
#define MATERIAL_MAIN(i) uintBitsToFloat(BufferMaterialMain_B.data[i])

#define SAMPLE(name, uv) texture(sampler2D(name, name##_S), uv)
#define SAMPLE_LOD(name, uv) textureLod(sampler2D(name, name##_S), uv, 0.0)
#define OUT(target, value) target = floatBitsToUint(value)
#define TEX(n) texture(sampler2D(Sampler_sMaterialInput##n, Sampler_sMaterialInput##n##_S)
#define IN_FRAGCOORD vec4(gl_FragCoord.xyz, 1.0 / gl_FragCoord.w)
#define IN_FRONT vec4(gl_FrontFacing ? 1.0 : 0.0)

// The cascade a shadow instance draws, and its rows in the cascade buffer.
#define CASCADE_INDEX (texelFetch(sBufferStartInstance, int(MeshBatch.sMeshBatchIndex)).x + IN_INSTANCE.x)
#define CASCADE_FLOAT vec4(float(CASCADE_INDEX))
#define CASCADE_ROW(row) texelFetch(sBufferShadowCascades, int(CASCADE_INDEX) * 13 + row)
