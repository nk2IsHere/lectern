// The sampling and output forms of the post effects' bodies. A texture X
// samples with the sampler X_S that its effect defines.
#define SAMPLE(name, uv) texture(sampler2D(name, name##_S), uv)
#define SAMPLE_LOD(name, uv) textureLod(sampler2D(name, name##_S), uv, 0.0)
#define OUT(target, value) target = (value)
