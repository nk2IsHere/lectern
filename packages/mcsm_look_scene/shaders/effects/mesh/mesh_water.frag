#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex mesh/mesh_clustered.vert
// Water in a build-time mod's look. It stands for the custom surfaces that
// draw the game's water and keeps their colour and their two moving layers
// of waves. The water is clear and takes its colour from the way of the light
// to the ground behind it. It refracts the ground, throws caustics on it and
// reflects the sky. Each texel of the surface has a normal of its own, which
// makes the sun and the lamps glitter. DATA 1 is the form of a surface whose vertex stage
// moves the coordinates, 2 of one whose painted alpha fades its edge.
precision highp float;
precision highp int;

// The look's own light of the surroundings stands for that of Enlighten. The
// builder asks for no such form, but the cook compiles every one.
#if BOUNCE
#undef ENLIGHTEN
#define ENLIGHTEN 0
#endif
#include "bodies/effect.glsl"
#include "bodies/buffer_camera.glsl"
#include "bodies/look_values.glsl"
#include "bodies/buffer_light_env.glsl"
#if !ENLIGHTEN
#include "bodies/buffer_light_ambient.glsl"
#endif
#if CIN_LIGHTING
#include "bodies/buffer_light_cin.glsl"
#endif
#include "bodies/buffer_light_env_data_high.glsl"
#include "bodies/buffer_object.glsl"
#include "bodies/standard_block.glsl"
#include "bodies/look_water.glsl"

// static LIGHTMAP
// static ENLIGHTEN
// static CIN_LIGHTING
// static DATA 0 1 2
// static AIR
// static BOUNCE

#define ENV_LIGHTING 1

layout(constant_id = 0) const float ENV_KEY_LIGHT = 0.0;
layout(constant_id = 1) const float SHADING = 0.0; // values 0 1 2 3 4
layout(constant_id = 8) const float REFLECT = 0.0;
#define MIRROR_NOW 1

uniform texture2D Sampler_sMaterialInput0;
uniform texture2D Sampler_sMaterialInput1;
uniform textureBuffer sBufferShadowCascades;
uniform texture2DArray Sampler_sEVSMShadow0;
uniform texture2D Sampler_sCascadeDepth;
uniform texture2D Sampler_sGlassShadow;
uniform texture2D Sampler_HBAO;
uniform texture2D Sampler_sLinearDepthMap;
uniform texture2D Sampler_sLookBehind;
uniform sampler s0;
uniform sampler s1;
#define Sampler_sMaterialInput0_S s0
#define Sampler_sMaterialInput1_S s1
uniform sampler s5;
#define Sampler_sEVSMShadow0_S s5
uniform utexture3D Sampler_sLightGrid;
uniform textureBuffer sLightEnvDepthParameters;
uniform texture2DArray Sampler_sLightEnvShadowGoboMap;
uniform sampler s6;
#define Sampler_sLightEnvShadowGoboMap_S s6
#if CIN_LIGHTING
uniform texture2D Sampler_sEVSMShadow1;
uniform sampler s7;
#define Sampler_sEVSMShadow1_S s7
#endif
#if ENLIGHTEN
uniform texture2DArray Sampler_sEnlightenMap;
uniform sampler s8;
#define Sampler_sEnlightenMap_S s8
#endif
#if LIGHTMAP
uniform texture2DArray Sampler_sLightMap0;
uniform sampler s9;
#define Sampler_sLightMap0_S s9
#endif
#if AIR
uniform texture3D Sampler_sLookAir;
uniform sampler s10;
#define Sampler_sLookAir_S s10
#include "bodies/look_air.glsl"
#endif
uniform sampler s11;
#define Sampler_sLookBehind_S s11
uniform texture2D Sampler_sLookTrace;
uniform texture2D Sampler_sLookTraceOther;
uniform texture2D Sampler_sLookMirror;
uniform sampler s14;
#define Sampler_sLookMirror_S s14

#if BOUNCE
#include "Gi/bodies/probe_block.glsl"
uniform textureBuffer giProbes;
uniform texture2D giIrradiance;
uniform texture2D giDistance;
uniform sampler s13;
#define giIrradiance_S s13
#define giDistance_S s13
#define GI_SAMPLER s13
#include "Gi/bodies/gi_probes.glsl"
uniform utexture3D giCells;
uniform texture2D giSides;
uniform texture2D giSidesLamps;
#include "bodies/look_sides.glsl"
#endif

layout(location = 0) in vec4 uv; // TEXCOORD0
#if LIGHTMAP || ENLIGHTEN
layout(location = 1) in vec4 lightUv; // TEXCOORD2
#endif
layout(location = 2) in vec4 tangentIn; // TEXCOORD3
layout(location = 3) in vec4 depth; // TEXCOORD4
layout(location = 4) in vec4 normalIn; // TEXCOORD5
layout(location = 5) in vec4 world; // TEXCOORD6
#if ENLIGHTEN
layout(location = 6) in vec4 ambientLight; // COLOR0
layout(location = 7) in vec4 ambientSpecular; // COLOR1
#endif
#if DATA
layout(location = 11) in vec4 vertexData; // TEXCOORD1
#endif
layout(location = 0) out vec4 o0;
layout(location = 1) out vec4 o1;

// The fields that mesh_light.glsl reads of a surface.
struct SurfaceOut {
  vec3 albedo;
  vec3 emissive;
  float alpha;
  float glow;
  vec3 specular;
  float gloss;
  float glowAlpha;
};

#include "bodies/mesh_light.glsl"
#include "bodies/lit_types.glsl"
#define OPEN_WATER 1
#include "bodies/look_caustics.glsl"
#include "bodies/lit_light.glsl"

// The camera's axis to the right for 0 and up for 1.
vec3 viewRow(int i) {
  return vec3(Camera.sViewMatrix[0][i], Camera.sViewMatrix[1][i], Camera.sViewMatrix[2][i]);
}

vec2 turned(vec2 at, uint row, uint offset) {
  vec4 m = waterRow(row);
  return vec2(at.x * m.x + at.y * m.z, at.x * m.y + at.y * m.w) + waterPair(offset);
}

// The coordinates of the two layers of waves and of the colour's texture.
void coordinates(out vec4 waves, out vec2 colour) {
#if DATA == 1
  waves = uv;
  colour = vertexData.xy;
#else
  float time = Scene.sMaterialSceneTime;
  vec2 flow = waterPair(Water.first.x) * time;
  vec2 at = uv.xy + flow;
  float tile = 1.0 / max(waterValue(Water.second.x, 1.0), 0.001);
  vec2 a = at + vec2(waterValue(Water.first.y, 0.0) * time, 0.0);
  vec2 b = at + vec2(waterValue(Water.second.y, 0.0) * time, 0.0);
  waves = vec4(turned(a, Water.first.w, Water.third.x), turned(b, Water.second.w, Water.third.y)) * tile;
  colour = turned(uv.zw + flow, Water.third.z, Water.third.w);
#endif
}

// The slope of the look's own waves at a place on the ground plan, a sum of
// sine waves whose heading turns from one to the next.
vec2 ripples(vec2 at, float time, float shortest) {
  vec2 slope = vec2(0.0);
  float angle = 0.6, frequency = 1.1, height = 1.0;
  for (int i = 0; i < 6; i++) {
    vec2 to = vec2(cos(angle), sin(angle));
    float phase = dot(at, to) * frequency + time * (0.7 + 0.35 * float(i));
    float crest = exp(sin(phase) - 1.0);
    float shows = 1.0 - smoothstep(0.7, 2.0, shortest * frequency);
    slope += to * (crest * cos(phase) * height * shows);
    // A wave pulls the smaller ones to its crest.
    at += to * crest * 0.25 / frequency;
    angle += 1.396;
    frequency *= 1.55;
    height *= 0.78;
  }
  return slope;
}

// The slope of the texel of the surface at [at], which turns with the time.
// The texels repeat with each block as those of a texture do. The steepest one
// leans by 15 degrees and most are nearly flat, so that the sparks gather
// around the mirror image of the sun and end 30 degrees from it. The cells grow with the distance to stay at
// [pixel] or above, in steps that change cell by cell.
vec2 glitter(vec2 at, float time, float pixel) {
  float level = max(log2(pixel * 16.0 * 1.3), 0.0);
  vec2 coarse = floor(at * 16.0 / exp2(floor(level) + 1.0));
  float cells = 16.0 / exp2(floor(level + litNoise(coarse)));
  vec2 cell = mod(floor(at * cells), 16.0);
  float lean = litNoise(cell + 3.0), turn = litNoise(cell.yx + 31.0), speed = litNoise(cell + 57.0);
  float angle = 6.2831 * turn + time * (0.5 + speed) * (turn > 0.5 ? 1.0 : -1.0);
  return vec2(cos(angle), sin(angle)) * (0.27 * lean * sqrt(lean));
}

void main() {
  vec3 position = world.xyz;
  vec3 side = normalize(normalIn.xyz);
  vec3 eye = Camera.sCameraPosition - position;
  float away = length(eye);
  vec3 toEye = eye / away;
  if (dot(side, toEye) < 0.0) side = -side;
  shadowNormal = side;
  float flatness = step(0.7, abs(side.y));
  bool below = side.y < -0.7;
  float time = Scene.sMaterialSceneTime;

  vec4 waves;
  vec2 colourAt;
  coordinates(waves, colourAt);
  float calm = exp2(-away / max(waterValue(Water.fourth.x, 45.0), 1.0));
  vec3 a = texture(sampler2D(Sampler_sMaterialInput0, Sampler_sMaterialInput0_S), waves.xy).wzy * 2.0 - 1.0;
  vec3 b = texture(sampler2D(Sampler_sMaterialInput0, Sampler_sMaterialInput0_S), waves.zw).wzy * 2.0 - 1.0;
  vec2 slope = (a.xy * waterValue(Water.first.z, 0.0) + b.xy * waterValue(Water.second.z, 0.0)) * calm;
  vec3 tangent = normalize(tangentIn.xyz);
  vec3 bitangent = cross(side, tangent) * tangentIn.w;
  vec3 tilt = tangent * slope.x + bitangent * slope.y;
  float pixel = max(length(dFdx(position)), length(dFdy(position)));
  vec2 own = ripples(position.xz * Water.look.w, time, pixel * Water.look.w) * 0.2;
  tilt = tilt * 0.8 - vec3(own.x, 0.0, own.y) * flatness;
  tilt -= side * dot(tilt, side);
  vec3 normal = normalize(side + tilt * Water.look.y);
  float texels = sqrt(length(dFdx(position)) * length(dFdy(position)));
  vec2 spark = glitter(position.xz, time, texels) * flatness;
  vec3 texelNormal = normalize(side + tilt * (0.3 * Water.look.y) + vec3(spark.x, 0.0, spark.y));
  // The camera sees the sides of the waves that face it. The mirror takes
  // flatter waves for this reason.
  // The drawn scene in the water bends more than a plain sky does.
  float bends = REFLECT > 0.5 ? 0.15 : 0.4;
  vec3 flatter = normalize(side + tilt * (bends * Water.look.y));
  float seen = dot(flatter, toEye);
  if (seen < 0.05) flatter = normalize(flatter + toEye * (0.05 - seen));

  // The colour of the game with its texture.
  float texel = texture(sampler2D(Sampler_sMaterialInput1, Sampler_sMaterialInput1_S), colourAt).x;
  vec3 tint = waterColour(Water.fifth.x) * unpackUnorm4x8(Scene.lookWater).rgb * 2.0;
  float depthOf = max(Water.look.x * Scene.lookWaterDepth, 0.01);
  // Falling water shows its texture, which tells it from a pane of glass.
  float drawn = max(Water.more.y, 0.7 * (1.0 - flatness));
  vec3 body = mix(tint, vec3(1.0), texel * drawn);

  // The way of the light through the water to the ground.
  float far = Camera.sCameraFar, stretch = away / max(depth.w * far, 0.0001);
  vec2 at = gl_FragCoord.xy * Camera.sBackbufferParams.xy;
  ivec2 last = textureSize(Sampler_sLinearDepthMap, 0) - 1;
  float ground = texelFetch(Sampler_sLinearDepthMap, ivec2(gl_FragCoord.xy), 0).x * far;
  float thick = max(ground - depth.w * far, 0.0) * stretch;
  vec3 bend = normal - side;
  vec2 across = vec2(dot(bend, viewRow(0)), -dot(bend, viewRow(1)));
  vec2 bent = at + across * (Water.look.z * min(thick, 2.0) / max(away, 1.0));
  bent = clamp(bent, vec2(0.0), vec2(1.0));
  float bentGround = texelFetch(Sampler_sLinearDepthMap, min(ivec2(bent * vec2(last + 1)), last), 0).x * far;
  if (bentGround < depth.w * far) {
    bent = at;
    bentGround = ground;
  }
  float through = max(bentGround - depth.w * far, 0.0) * stretch;
  if (flatness < 0.5) through = min(through, 0.5);
  // From below the water is the side of the camera, and air is behind.
  if (below) through = min(through, 0.5 * depthOf);
  // Water takes the colours that it does not show first. The thinnest water
  // has a tint already, which shows its edge.
  float strongest = max(max(tint.r, tint.g), max(tint.b, 0.001));
  vec3 shows = exp(-(through + 0.3) / depthOf * (1.6 - 1.2 * tint / strongest));

  LitGrid grid;
  vec2 size = vec2(textureSize(Sampler_sMaterialInput1, 0).xy);
  grid.texel = 1.0 / size;
  grid.at = colourAt * size;
  grid.dx = dFdx(grid.at);
  grid.dy = dFdy(grid.at);
  grid.footprint = 1.0;
  grid.u = grid.v = vec3(0.0);
  LitMaterial m;
  m.side = side;
  m.normal = texelNormal;
  m.mirror = flatter;
  m.from = position;
  m.wide = 1.0;
  m.shift = vec2(0.0);
  if (REFLECT > 0.5 && flatness > 0.5) {
    // The mirror steps with the texels while one is larger than a pixel. The
    // slope of the waves on the screen leads to the normal at the centre.
    vec2 toX = dFdx(position.xz), toY = dFdy(position.xz);
    vec3 turnX = dFdx(flatter), turnY = dFdy(flatter);
    float turn = toX.x * toY.y - toX.y * toY.x;
    vec2 off = ((floor(position.xz * 16.0) + 0.5) / 16.0 - position.xz) * (1.0 - smoothstep(0.5, 1.0, pixel * 16.0));
    if (abs(turn) > 1e-12) {
      m.from.xz += off;
      m.wide = max(1.0 / (texels * 16.0), 1.0);
      m.shift = vec2(off.x * toY.y - off.y * toY.x, toX.x * off.y - toX.y * off.x) / turn;
      m.mirror = normalize(flatter + turnX * m.shift.x + turnY * m.shift.y);
    }
  }
  m.plane = m.mirror;
  m.diffuseNormal = side;
  m.diffuse = vec3(1.0);
  m.f0 = vec3(below ? 0.0 : 0.02);
  m.roughness = clamp(Water.more.x, 0.02, 1.0);
  m.polish = 1.0;
  m.clear = 0.0;
  m.gleam = vec3(Water.more.w);
  m.emissive = vec3(0.0);
  m.glow = 0.0;
  m.through = vec3(0.0);
  LitSum light = litPixel(m, grid, position, toEye);

  // The water has its own colour in a yellow light too.
  light.diffuse = body * mix(vec3(dot(light.diffuse, vec3(0.3, 0.59, 0.11))), light.diffuse, 0.4);

  float hidden = 1.0 - dot(shows, vec3(0.3, 0.59, 0.11));
  // Deep water scatters less light back.
  vec3 scattered = light.diffuse * mix(0.6, Water.more.z, hidden) * (1.0 - shows);
  // The texture lies on the water as a thin film.
  float film = 0.25 * texel * drawn;
  scattered += light.diffuse * film;
  float mirror = litReflectance(m.f0, m.roughness, clamp(dot(flatter, toEye), 0.0, 1.0)).x;
  vec3 passes = shows * (1.0 - film) * (1.0 - mirror);

  vec3 colour = scattered * (1.0 - mirror) + light.specular + waterColour(Water.fifth.y);
  colour = fog(colour, position - Camera.sCameraPosition);
  float luminance = dot(colour, vec3(0.3, 0.59, 0.11));
  colour = mix(colour, luminance * Scene.sColorPlaneColor.xyz, Scene.sColorPlaneColor.w);
  colour = min(colour * Camera.sExposure, vec3(8.0));

  vec3 behind = textureLod(sampler2D(Sampler_sLookBehind, Sampler_sLookBehind_S), bent, 0.0).rgb;
  float web = unpackUnorm4x8(Scene.lookCaustics).x * 4.0;
  if (web > 0.0 && flatness > 0.5 && !below && FEATURE(ENV_KEY_LIGHT)) {
    // The place of the ground that the bent ray shows.
    vec2 moved = 2.0 * (bent - at) / vec2(Camera.sProjectionMatrix[0].x, Camera.sProjectionMatrix[1].y);
    vec3 bed = Camera.sCameraPosition - toEye * (bentGround * stretch) +
               bentGround * (moved.x * viewRow(0) - moved.y * viewRow(1));
    vec3 toX = dFdx(bed), toY = dFdy(bed);
    vec3 up = normalize(cross(toX, toY) + vec3(0.0, 1e-9, 0.0));
    up *= dot(up, toEye) < 0.0 ? -1.0 : 1.0;
    // The centre of a texel of the ground. The place across its side stays,
    // as a block's side lies between two texels.
    vec3 texelAt = mix((floor(bed * 16.0) + 0.5) / 16.0, bed, step(0.7, abs(up)));
    vec3 sun = LightEnv.sLightEnvKeyDirection;
    // The grid has no way along its texels, thus the one cell stays in place.
    LitCells one = LitCells(Scene.lookLight.w > 0.0, 1, vec2(1.0));
    float lit = litKeyShadow(grid, one, one.hard ? texelAt : bed, up, toX, toY).w;
    // The sides of the blocks get little of it.
    lit *= mix(0.15, 1.0, step(0.7, up.y)) * step(0.05, dot(up, sun));
    lit *= web * smoothstep(0.0, 0.2, through) * exp(-through / (1.5 * depthOf));
    vec2 from = texelAt.xz + sun.xz / max(sun.y, 0.2) * (position.y - texelAt.y);
    float line = causticsAt(from, time, pixel * bentGround * stretch / away);
    vec3 light = LightEnv.sLightEnvKeyColor * unpackUnorm4x8(Scene.lookSun).rgb *
                 (2.0 * LightEnv.sLightEnvKeyDiffuseIntensity * Scene.lookLight.x * Camera.sExposure);
    behind *= max(1.0 + lit * (1.1 * line - 0.3), 0.0);
    behind += light * (0.1 * lit * line);
  }

  // The blend leaves the mean share of the scene that is drawn already, with
  // the blended surfaces behind the water. The rest of what shows through
  // comes from the copy of the opaque scene.
  float mean = min(dot(passes, vec3(0.3, 0.59, 0.11)), 0.95);
  float alpha = 1.0 - mean;
  vec3 here = textureLod(sampler2D(Sampler_sLookBehind, Sampler_sLookBehind_S), at, 0.0).rgb;
#if AIR
  vec4 air = airBefore(gl_FragCoord);
  colour = colour * air.a + air.rgb * (1.0 - mean);
#endif
  vec3 whole = colour + behind * passes;
  vec3 over = (whole - here * (1.0 - alpha)) / alpha;
  alpha *= Object.sObjectAlpha;
#if DATA == 2
  alpha *= clamp(vertexData.w, 0.0, 1.0);
#endif
  o0 = vec4(over, alpha);
  float shine = dot(light.specular, vec3(0.3, 0.59, 0.11));
  o1 = vec4(0.0, smoothstep(Scene.lookSurface.y, 2.0 * Scene.lookSurface.y, shine), 0.0, alpha);
}
