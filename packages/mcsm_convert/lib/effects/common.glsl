// What every effect reads through: buffers and samplers by name, defined per
// shader by the slicer as <Name>_B and <Name>_S.
#define CAMERA(i) uintBitsToFloat(BufferCamera_B.data[i])
#define SCENE(i) uintBitsToFloat(BufferScene_B.data[i])
#define POST(i) uintBitsToFloat(BufferPost_B.data[i])
#define OBJECT(i) uintBitsToFloat(BufferObject_B.data[i])
#define LIGHT_ENV(i) uintBitsToFloat(BufferLightEnv_B.data[i])
#define INSTANCE(i) uintBitsToFloat(BufferInstance_B.data[i])
#define CIN(i) uintBitsToFloat(BufferLightCin_B.data[i])
#define AMBIENT(i) uintBitsToFloat(BufferLightAmbient_B.data[i])
#define MATERIAL_BASE(i) uintBitsToFloat(BufferMaterialBase_B.data[i])
#define MATERIAL_MAIN(i) uintBitsToFloat(BufferMaterialMain_B.data[i])
#define GAUSSIAN(i) uintBitsToFloat(BufferGaussian_B.data[i])
#define SIMPLE(i) uintBitsToFloat(BufferSimple_B.data[i])
#define HBAO(i) uintBitsToFloat(BufferHBAO_B.data[i])
#define SHADOW(i) uintBitsToFloat(BufferShadow_B.data[i])

#define SAMPLE(name, uv) texture(sampler2D(name, name##_S), uv)
#define SAMPLE_LOD(name, uv) textureLod(sampler2D(name, name##_S), uv, 0.0)
#define OUT(target, value) target = floatBitsToUint(value)
#define TEX(n) texture(sampler2D(Sampler_sMaterialInput##n, Sampler_sMaterialInput##n##_S)
#define IN_FRAGCOORD vec4(gl_FragCoord.xyz, 1.0 / gl_FragCoord.w)
#define IN_FRONT vec4(gl_FrontFacing ? 1.0 : 0.0)

// The cascade a shadow instance draws, and its rows in the cascade buffer.
#define CASCADE_INDEX (texelFetch(sBufferStartInstance, int(BufferMeshBatch_B.data[0].x)).x + IN_INSTANCE.x)
#define CASCADE_FLOAT vec4(float(CASCADE_INDEX))
#define CASCADE_ROW(row) texelFetch(sBufferShadowCascades, int(CASCADE_INDEX) * 13 + row)
