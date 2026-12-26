// The types of values that need no more than 16 bits, such as colours, normals
// and shares. The GPU of a Mac keeps two of them in a register, and the fewer
// registers a program needs the more pixels run at once. The other GPUs take
// them as 32 bits.
#ifndef HALF_TYPES
#define HALF_TYPES
#if defined(IMPELLER_TARGET_METAL)
#extension GL_EXT_shader_explicit_arithmetic_types_float16 : require
#define half1 float16_t
#define half2 f16vec2
#define half3 f16vec3
#define half4 f16vec4
// The functions of the language with values of both sizes, which it would else
// take as an ambiguous call.
float dot(half3 a, vec3 b) { return dot(vec3(a), b); }
float dot(vec3 a, half3 b) { return dot(a, vec3(b)); }
vec3 reflect(vec3 a, half3 b) { return reflect(a, vec3(b)); }
float max(half1 a, float b) { return max(float(a), b); }
float max(float a, half1 b) { return max(a, float(b)); }
vec3 max(half3 a, vec3 b) { return max(vec3(a), b); }
vec3 max(vec3 a, half3 b) { return max(a, vec3(b)); }
float min(half1 a, float b) { return min(float(a), b); }
float min(float a, half1 b) { return min(a, float(b)); }
vec3 min(half3 a, vec3 b) { return min(vec3(a), b); }
vec3 min(vec3 a, half3 b) { return min(a, vec3(b)); }
float clamp(half1 x, float a, float b) { return clamp(float(x), a, b); }
float smoothstep(float a, float b, half1 x) { return smoothstep(a, b, float(x)); }
float step(float a, half1 x) { return step(a, float(x)); }
float mix(float a, float b, half1 x) { return mix(a, b, float(x)); }
float mix(half1 a, float b, float x) { return mix(float(a), b, x); }
float mix(float a, half1 b, float x) { return mix(a, float(b), x); }
float mix(half1 a, half1 b, float x) { return mix(float(a), float(b), x); }
vec3 mix(vec3 a, vec3 b, half1 x) { return mix(a, b, float(x)); }
vec3 mix(half3 a, vec3 b, float x) { return mix(vec3(a), b, x); }
vec3 mix(vec3 a, half3 b, float x) { return mix(a, vec3(b), x); }
vec3 mix(half3 a, half3 b, float x) { return mix(vec3(a), vec3(b), x); }
vec3 mix(half3 a, vec3 b, half1 x) { return mix(vec3(a), b, float(x)); }
vec3 mix(vec3 a, half3 b, half1 x) { return mix(a, vec3(b), float(x)); }
#else
#define half1 float
#define half2 vec2
#define half3 vec3
#define half4 vec4
#endif
#endif
