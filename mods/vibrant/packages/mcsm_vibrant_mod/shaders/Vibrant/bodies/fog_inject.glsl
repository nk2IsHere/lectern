// The body of fog_inject.comp and fog_inject_maps.comp. SUN_MAPS takes the
// sun's shadow from the two depth maps of a scene that the look lights anew,
// which has no light grid.
#include "Vibrant/bodies/fog_block.glsl"

#if SUN_MAPS
uniform texture3D history; // t0
uniform sampler s0;
// A layer for what stands still and one for what moves
uniform texture2DArray sunNear;
uniform texture2D sunFar;

// The rows of LookLight.sunMaps
uniform SunMaps {
  vec4 near[3];
  vec4 far[3];
  vec4 size;
} maps;

// The glowing blocks as LookLight.lamps holds them, in the layout of the block
// Lamps of mcsm_look_scene's bodies/sunlit_lamps.glsl
uniform Lamps {
  vec4 screen;
  vec4 at[32];
  vec4 colour[32];
  vec4 facing[32];
  vec4 deep[32];
  uvec4 cells[432];
} glowing;
uniform texture2DArray lampShadows;
// The colour and the depth of the glass beside the near map
uniform texture2D glassColour;
uniform texture2D fogReach;
#else
// The scene's local lights as LookLight.list holds them.
uniform LightList {
  uvec4 positions[128];
  uvec4 directions[128];
  uvec4 colours[128];
  uvec4 places[128];
  uvec4 matrices[256];
} lights;

uniform texture3D history; // t0
uniform sampler s0;
uniform texture2DArray shadowMaps; // t1
uniform sampler s1;
uniform textureBuffer shadowCascades;
uniform utexture3D lightGrid;
uniform textureBuffer lightGridSlices;
// The colour and the depth of the glass in a square per cascade, one texel in
// a frame without glass
uniform texture2D glassColour;
uniform texture2D fogReach;
#endif

layout(rgba16f) uniform image3D scatter;

#if !SUN_MAPS
vec4 halves(uvec2 v) {
  return vec4(unpackHalf2x16(v.x), unpackHalf2x16(v.y));
}

#include "Vibrant/bodies/fog_shadow.glsl"
#endif

// One forward lobe after Henyey and Greenstein with a small even part. 1 is
// the mean over all directions. The lobe levels off towards the sun, where
// it would turn the scene white.
float phase(float cosine) {
  float g = cb0.scatter.x;
  float d = max(1.0 + g * g - 2.0 * g * cosine, 1e-3);
  float lobe = (1.0 - g * g) / (d * sqrt(d));
  return 0.05 + 0.95 * lobe / (1.0 + 0.1 * lobe);
}

// The phase of the key light. Air that would give less than the fog's least
// light stays clear, against a veil over dark places far from the sun.
float sunPhase(float cosine) {
  return max(phase(cosine) - cb0.sunDirection.w, 0.0);
}

float rayNoise(vec2 at) {
  vec2 cell = floor(at), f = at - cell;
  f = f * f * (3.0 - 2.0 * f);
  vec4 n = fract(sin(vec4(0.0, 12.9898, 78.233, 91.2228) + dot(cell, vec2(12.9898, 78.233))) * 43758.547);
  return mix(mix(n.x, n.y, f.x), mix(n.z, n.w, f.x), f.y);
}

// The share of the light from [l] that reaches [p] through waves on a surface
// of water, which bundle it into moving rays. Its mean is about 1.
float waveRays(vec3 p, vec3 l) {
  if (cb0.air.w <= 0.0) return 1.0;
  // Each ray is a line towards the light, so all its points have one place on
  // the plan.
  vec2 at = (p.xz - l.xz / max(l.y, 0.3) * p.y) * cb0.image.w;
  float t = cb0.depth.w * 0.12;
  float n = 0.6 * rayNoise(at + vec2(t, 0.4 * t)) + 0.4 * rayNoise(at * 2.3 - vec2(0.7 * t, t) + 17.0);
  return mix(1.0, 3.0 * smoothstep(0.42, 0.8, n), cb0.air.w);
}

// The light of a beam whose share [clear] of the air beside it lies in shade.
// The mood gives what light keeps in the open and how strong a beam is.
float beamShare(float clear) { return cb0.shape.z + cb0.shape.x * clear; }

// The share of a light that shines through waves. They bundle it into rays, so
// it has beams in the open too.
float waveShare(vec3 p, vec3 l) {
  return waveRays(p, l) * (cb0.shape.x > 0.0 && cb0.air.w > 0.0 ? beamShare(0.35) : 1.0);
}

// The numbers from 0 to 1 of this froxel and frame, set by main.
vec3 chance;

// The way across the light [l] to a place [i] beside and above a beam, at most
// 5 metres away. A low light has the ground on the lower side, whose shade
// would make a beam of every open meadow.
vec3 besideBeam(vec3 l, int i) {
  vec3 u = abs(l.y) < 0.999 ? normalize(vec3(l.z, 0.0, -l.x)) : vec3(1.0, 0.0, 0.0), v = cross(l, u);
  if (v.y < 0.0) v = -v;
  vec2 r = fract(chance.xy + float(i) * vec2(0.7548777, 0.5698403));
  float turn = 3.1415927 * r.x, way = 5.0 * sqrt(0.05 + 0.95 * r.y);
  return (u * cos(turn) + v * sin(turn)) * way;
}

#if SUN_MAPS
// Whether the sun reaches the place p, from the near map where that holds it
// and from the far one behind.
float sunVisible(vec3 p) {
  vec4 at = vec4(p, 1.0);
  vec3 s = vec3(dot(at, maps.near[0]), dot(at, maps.near[1]), dot(at, maps.near[2]));
  float last = maps.size.x - 1.0;
  if (min(s.x, s.y) >= 0.0 && max(s.x, s.y) <= last) {
    float first = min(texelFetch(sunNear, ivec3(s.xy, 0), 0).x, texelFetch(sunNear, ivec3(s.xy, 1), 0).x);
    return first + 0.0003 < s.z ? 0.0 : 1.0;
  }
  s = vec3(dot(at, maps.far[0]), dot(at, maps.far[1]), dot(at, maps.far[2]));
  if (min(s.x, s.y) < 0.0 || max(s.x, s.y) > last) return 1.0;
  return texelFetch(sunFar, ivec2(s.xy), 0).x + 0.0003 < s.z ? 0.0 : 1.0;
}
#endif

// The fall of the light of a lamp whose radius is size in the air, at the square
// d2 of the distance. With beam.w above 0 the air beside the lamp gives a part
// of its light to the air further away, where things before the lamp cut it
// into shafts.
float lampFall(float d2, float size, float thick) {
  float even = cb0.beam.w * size * 0.5;
  return 0.05 * size * size * (1.0 + 3.0 * cb0.beam.w) / (d2 + 0.1 + 0.25 * thick * thick + even * even);
}

// The density of drifting smoke at the place p as a factor, about 1 in the mean.
// It rises by 0.6 metres a second and drifts as fast to the side.
float smoke(vec3 p) {
  if (cb0.beamDirection.w <= 0.0) return 1.0;
  float t = cb0.depth.w;
  vec3 q = p * 0.22 + vec3(0.11, -0.13, 0.06) * t;
  float level = floor(q.y), up = q.y - level;
  vec2 low = q.xz + level * vec2(17.3, 9.1), high = low + vec2(17.3, 9.1);
  float wide = mix(rayNoise(low), rayNoise(high), up * up * (3.0 - 2.0 * up));
  float fine = rayNoise(vec2(q.x + q.z, q.y - q.z) * 2.7 + 0.15 * t);
  return mix(1.0, 2.6 * smoothstep(0.25, 0.85, 0.7 * wide + 0.3 * fine), cb0.beamDirection.w);
}

#if SUN_MAPS
// Whether the lamp i lights a place d away from it, as lampOpen of
// bodies/sunlit_lamps.glsl.
float lampOpen(int i, vec3 d) {
  float slot = glowing.colour[i].w;
  if (slot < 0.0) return 1.0;
  vec3 a = abs(d);
  int axis = a.x >= a.y && a.x >= a.z ? 0 : a.y >= a.z ? 1 : 2;
  float m = max(a[axis], 0.001), near = fract(slot) * 16.0, far = 1.0 / glowing.at[i].w + 1.0;
  if (m <= near) return 1.0;
  float size = glowing.screen.w;
  vec2 to = (vec2(d[(axis + 1) % 3], d[(axis + 2) % 3]) / m * 0.5 + 0.5) * size;
  ivec3 texel = ivec3(clamp(ivec2(to), ivec2(0), ivec2(int(size) - 1)), int(slot) * 6 + axis * 2 + (d[axis] < 0.0 ? 1 : 0));
  float first = min(texelFetch(lampShadows, texel, 0).x, texelFetch(lampShadows, texel + ivec3(0, 0, 48), 0).x);
  // The share of the shadow that shows, as in that body
  float share = min(fract(glowing.facing[i].w) * 2.05, 1.0);
  return first < far / (far - near) * (1.0 - near / m) ? 1.0 - share : 1.0;
}

// The halos of the glowing blocks, which fall off as those of the lights of
// the other scenes.
vec3 localLights(vec3 p, vec2 uv, float z, float thick) {
  if (cb0.scatter.y <= 0.0) return vec3(0.0);
  vec3 sum = vec3(0.0);
  ivec2 at = clamp(ivec2(uv * vec2(16.0, 9.0)), ivec2(0), ivec2(15, 8));
  int cell = (clamp(int(2.0 * log2(max(z, 1.0))), 0, 11) * 9 + at.y) * 16 + at.x;
  uint bits = glowing.cells[cell >> 2][cell & 3];
  while (bits != 0u) {
    int i = findLSB(bits);
    bits &= bits - 1u;
    vec4 facing = glowing.facing[i];
    vec3 d = p - glowing.at[i].xyz;
    float inside = 0.0;
    if (facing.w > 3.5) {
      // The air takes the light of a beam from the nearest point of it, and all
      // of it within the beam.
      float along = clamp(dot(d, facing.xyz) / max(dot(facing.xyz, facing.xyz), 0.0001), 0.0, 1.0);
      d -= facing.xyz * along;
      inside = (-glowing.colour[i].w - 1.0) * (1.0 - along);
      d *= max(1.0 - inside / max(length(d), 0.0001), 0.0);
    }
    float d2 = max(dot(d, d), 1e-4), x = sqrt(d2) * abs(glowing.at[i].w);
    if (x >= 1.0) continue;
    float reach = (1.0 - x) * (1.0 - x);
    if (mod(facing.w, 2.0) > 0.5) {
      float c = clamp((dot(d / sqrt(d2), facing.xyz) - 0.2588) / 0.4483, 0.0, 1.0);
      reach *= c * c;
    }
    if (reach <= 0.0) continue;
    float size = min(1.0 / abs(glowing.at[i].w), 6.0);
    if (inside > 0.0) {
      // The wide beams have a cone of their own in the scene, thus thick air
      // adds no more than a haze to it.
      reach *= min(cb0.scatter.y, 0.5) * 0.05 * size * size / (d2 + 0.1 + 0.25 * thick * thick + inside * inside);
    } else {
      reach *= lampOpen(i, d) * cb0.scatter.y * lampFall(d2, size, thick);
    }
    sum += glowing.colour[i].rgb * reach;
  }
  return sum;
}
#endif

// Whether the key light reaches the place p at the view depth z.
float keyAt(vec3 p, float z, float froxel) {
#if SUN_MAPS
  return sunVisible(p);
#else
  float scale;
  vec4 at = cascadeAt(p, z, scale);
  return at.w < 0.0 ? 1.0
    : mapVisible(at.xy, cascadeLayer(at.w), at.z,
                 clamp(log2(froxel * scale * MAP_SIDE), 0.0, 4.0));
#endif
}

// The share of the key light in the lit air at the place p. Air is a beam where
// the air beside and above it is in shade, as below leaves or behind a window.
// That holds for a place whatever the view shows around it. The product of two
// places is the square of the shade in the mean of the frames, which leaves out
// the edge of a single large shadow.
float keyShare(vec3 p, float z, float froxel) {
  if (cb0.shape.x <= 0.0) return waveRays(p, cb0.sunDirection.xyz);
  if (cb0.air.w > 0.0) return waveShare(p, cb0.sunDirection.xyz);
  float shade = 1.0;
  for (int i = 0; i < 2 && shade > 0.0; i++) {
    shade *= 1.0 - keyAt(p + besideBeam(cb0.sunDirection.xyz, i), z, froxel);
  }
  return beamShare(shade);
}

// The colour of glass in the air, deeper than on a surface, as the beam is thin
// light over whatever is behind it. White glass stays white.
vec3 airTint(vec3 glass) {
  return glass * glass / max(max(glass.r, max(glass.g, glass.b)), 0.001);
}

// The mean of the colours that glass gives the key light on its way to the four
// places around p at the ways u and v to both sides.
vec3 glassAround(vec3 p, vec3 u, vec3 v) {
  vec4 at[4] = vec4[4](vec4(p + u + v, 1.0), vec4(p - u + v, 1.0), vec4(p + u - v, 1.0), vec4(p - u - v, 1.0));
  vec3 sum = vec3(0.0);
#if SUN_MAPS
  for (int i = 0; i < 4; i++) {
    vec3 s = vec3(dot(at[i], maps.near[0]), dot(at[i], maps.near[1]), dot(at[i], maps.near[2])), tint = vec3(1.0);
    if (min(s.x, s.y) >= 0.0 && max(s.x, s.y) <= maps.size.x - 1.0) {
      vec4 pane = texelFetch(glassColour, ivec2(s.xy), 0);
      if (pane.w + 0.0002 < s.z) tint = airTint(pane.rgb);
    }
    sum += tint;
  }
  return 0.25 * sum;
#else
  int high = textureSize(glassColour, 0).y;
  if (high < 2) return vec3(1.0);
  vec3 tints[4] = vec3[4](vec3(1.0), vec3(1.0), vec3(1.0), vec3(1.0));
  // The places that no cascade has held yet, a bit each. The rows of a cascade
  // are read once for all of them.
  uint open = 15u;
  for (int c = 0; c < int(cb0.sun.w) && open != 0u; c++) {
    vec4 ru = texelFetch(shadowCascades, c * 13 + 4), rv = texelFetch(shadowCascades, c * 13 + 5), rz = texelFetch(shadowCascades, c * 13 + 6);
    for (int i = 0; i < 4; i++) {
      if ((open >> i & 1u) == 0u) continue;
      vec3 s = vec3(dot(at[i], ru), dot(at[i], rv), dot(at[i], rz));
      if (min(min(s.x, s.y), s.z) < 0.0 || max(max(s.x, s.y), s.z) > 1.0) continue;
      open &= ~(1u << i);
      ivec2 to = clamp(ivec2(s.xy * float(high)), ivec2(0), ivec2(high - 1));
      vec4 pane = texelFetch(glassColour, to + ivec2(c * high, 0), 0);
      if (pane.w + 0.0002 < s.z) tints[i] = airTint(pane.rgb);
    }
  }
  return 0.25 * (tints[0] + tints[1] + tints[2] + tints[3]);
#endif
}

// The key light on the place p with the colour of the glass before it. With
// cells across the light a beam has whole steps. A cell shines when the light
// reaches all of its four quarters, thus the small holes between leaves make
// no beam.
vec3 keyOpen(vec3 p, float z, float froxel) {
  float cell = cb0.shape.w;
  vec3 u = cb0.across.xyz, v = cross(cb0.sunDirection.xyz, u);
  if (cell > 0.0) {
    vec2 at = vec2(dot(p, u), dot(p, v));
    vec2 move = (floor(at / cell) + 0.5) * cell - at;
    p += u * move.x + v * move.y;
  }
  // A smooth beam takes one place for the shadow and an area of a quarter of
  // a block for the glass, whose frame and gleams would speckle it.
  float wide = cell > 0.0 ? cell * 0.25 : 0.125;
  u *= wide;
  v *= wide;
  float open = keyAt(cell > 0.0 ? p + u + v : p, z, froxel);
  if (cell > 0.0) {
    if (open > 0.0) open *= keyAt(p - u + v, z, froxel);
    if (open > 0.0) open *= keyAt(p + u - v, z, froxel);
    if (open > 0.0) open *= keyAt(p - u - v, z, froxel);
  }
  if (open <= 0.0) return vec3(0.0);
  return open * glassAround(p, u, v);
}

vec3 sunLight(vec3 ray, float from, float to, float middle, vec3 view, int count, float start) {
  if (cb0.sun.w < 0.5) return vec3(0.0);
  // Most directions away from the sun have no light of it.
  float towards = sunPhase(dot(cb0.sunDirection.xyz, view));
  if (towards <= 0.0) return vec3(0.0);
  vec3 seen = vec3(0.0);
  float froxel = middle * 2.0 * length(cb0.right.xyz) / cb0.grid.x;
  for (int i = 0; i < count; i++) {
    float z = mix(from, to, fract(start + float(i) / float(count)));
    vec3 p = cb0.camera.xyz + ray * z;
    vec3 open = keyOpen(p, z, froxel);
    if (open.r + open.g + open.b > 0.0) seen += open * keyShare(p, z, froxel);
  }
  return cb0.sun.rgb * (seen / float(count) * towards);
}

#if !SUN_MAPS
vec3 localLight(int i, vec3 p, float thick, vec3 view) {
  vec4 place = uintBitsToFloat(lights.positions[i]);
  vec2 range = unpackHalf2x16(lights.positions[i].w);
  bool spot = range.x < 0.0;
  float inverse = abs(range.x);
  // A larger light is no lamp. A spot light with a shadow map makes beams
  // like the sun, such as the light from the surface of a sea. The others
  // light a sky or a crowd and stand nowhere.
  bool beam = inverse * cb0.scatter.z < 1.0;
  if (beam && (!spot || (lights.places[i].z & 0xffu) == 255u)) return vec3(0.0);
  vec3 d = place.xyz - p;
  float d2 = max(dot(d, d), 1e-4);
  float distance = sqrt(d2);
  if (distance * inverse >= 1.0) return vec3(0.0);
  vec3 L = d / distance;
  float reach = pow(max(1.0 - distance * inverse, 1e-5), range.y);
  if (spot) {
    vec3 axis = uintBitsToFloat(lights.directions[i].xyz);
    vec2 edge = unpackHalf2x16(lights.directions[i].w);
    float c = clamp(edge.y * (dot(-L, axis) - edge.x), 0.0, 1.0);
    reach *= c * c;
  }
  if (reach <= 0.0) return vec3(0.0);
  vec4 at = lightMapAt(i, -d, spot);
  // A shadow that comes or goes shows a part of itself, as in lit_light.glsl.
  if (at.w >= 0.0) reach *= mix(mapVisible(at.xy, at.w, at.z, 1.0), 1.0, float((lights.places[i].z >> 16) & 0xffu) / 255.0);
  // The scene's lights fall off without a bright core. The light in the air
  // falls off with the square of the distance, which is what shows a lamp's
  // place. The slice's thickness widens the core that its samples can miss.
  float size = min(1.0 / inverse, 6.0);
  float share = 1.0;
  if (beam && cb0.shape.x > 0.0 && cb0.air.w <= 0.0) {
    vec4 beside = lightMapAt(i, -(d - besideBeam(L, 0)), spot);
    share = beamShare(beside.w < 0.0 ? 0.0 : 1.0 - mapVisible(beside.xy, beside.w, beside.z, 1.0));
  } else if (beam) {
    share = waveShare(p, L);
  }
  reach *= beam ? cb0.image.z * share * phase(dot(L, view))
    : cb0.scatter.y * lampFall(d2, size, thick);
  uvec4 c = lights.colours[i];
  vec3 colour = vec3(uvec3(c.x, c.x >> 8, c.x >> 16) & 0xffu) * 0.003921569;
  return colour * colour * (unpackHalf2x16(c.z).x * reach);
}

vec3 localLights(vec3 p, vec2 uv, float z, float thick, vec3 view) {
  vec3 sum = vec3(0.0);
  vec2 slices = texelFetch(lightGridSlices, 0).xy;
  float slice = clamp(log2(z / cb0.right.w) * slices.x + slices.y, 0.0, 15.0);
  ivec3 cell = ivec3(ivec2(uv * cb0.image.xy) >> 5, int(slice));
  uvec4 words = texelFetch(lightGrid, cell, 0) & cb0.mask;
  for (int word = 0; word < 4; word++) {
    uint bits = words[word];
    while (bits != 0u) {
      int bit = findLSB(bits);
      bits &= bits - 1u;
      sum += localLight(bit + word * 32, p, thick, view);
    }
  }
  return sum;
}
#endif

// The place in the froxel that a frame looks at, from 0 to 1 on each axis. Each
// froxel has another order of places. With the same place in all of them the
// edge of a beam would jump by a froxel when the camera moves. The steps are
// the ones of Roberts' R3 sequence.
vec3 placeInFroxel(uvec3 v) {
  v = v * 1664525u + 1013904223u;
  v.x += v.y * v.z;
  v.y += v.z * v.x;
  v.z += v.x * v.y;
  v ^= v >> 16u;
  v.x += v.y * v.z;
  v.y += v.z * v.x;
  v.z += v.x * v.y;
  return fract(vec3(v >> 16u) / 65536.0 + cb0.grid.w * vec3(0.8191725, 0.6710436, 0.5497005));
}

void main() {
  ivec3 id = ivec3(gl_GlobalInvocationID), grid = ivec3(cb0.grid.xyz);
  if (any(greaterThanEqual(id, grid))) return;
  vec2 uv = (vec2(id.xy) + 0.5) / vec2(grid.xy);
  vec2 ndc = uv * vec2(2.0, -2.0) + vec2(-1.0, 1.0);
  float n = float(grid.z);
  // Two slices behind the farthest thing in and around its column a froxel has
  // no light. The mark is far enough below zero to show in a blend with others.
  if (float(id.z) > fogSlice(texelFetch(fogReach, id.xy, 0).x) * n + 2.0) {
    imageStore(scatter, id, vec4(0.0, 0.0, 0.0, HIDDEN));
    return;
  }
  float from = fogDepth(float(id.z) / n), to = fogDepth(float(id.z + 1) / n);
  float middle = fogDepth((float(id.z) + 0.5) / n);
  vec3 ray = cb0.forward.xyz + ndc.x * cb0.right.xyz + ndc.y * cb0.up.xyz;
  vec3 view = normalize(ray);

  // The light that the last frames have gathered at the middle of the froxel
  vec4 last = vec4(0.0);
  float keep = cb0.lastCamera.w;
  if (keep > 0.0) {
    vec3 d = cb0.camera.xyz + ray * middle - cb0.lastCamera.xyz;
    float z = dot(d, cb0.lastForward.xyz);
    vec3 at = vec3(vec2(dot(d, cb0.lastRight.xyz), -dot(d, cb0.lastUp.xyz)) /
                     max(z, 1e-4) * 0.5 + 0.5, fogSlice(z));
    bool held = z > 0.0 && all(greaterThanEqual(at, vec3(0.0))) && all(lessThanEqual(at, vec3(1.0)));
    if (held) last = textureLod(sampler3D(history, s0), at, 0.0);
    // A new target holds any bits, and a froxel that was hidden no light.
    if (!held || last.a < 0.0 || any(isnan(last)) || !all(lessThan(abs(last), vec4(1000.0)))) keep = 0.0;
  }
  // A flash of lightning is over before the history has faded. The light of the
  // last frames changes with it at once.
  vec3 gained = vec3(cb0.lastRight.w, cb0.lastUp.w, cb0.lastForward.w);
  // The slices take turns. A pixel sees the sum of all of them, thus every frame
  // renews the half of its air. A whole group of the program rests at a time.
  if (keep > 0.0 && cb0.up.w > 0.0 && ((id.z + int(cb0.up.w)) & 1) == 0) {
    imageStore(scatter, id, vec4(max(last.rgb + gained * (last.a / max(cb0.across.w, 1e-3)), vec3(0.0)), last.a));
    return;
  }

  vec3 place = placeInFroxel(uvec3(id));
  chance = placeInFroxel(uvec3(id) + 517u);
  uv += (place.xy - 0.5) / vec2(grid.xy);
  ndc = uv * vec2(2.0, -2.0) + vec2(-1.0, 1.0);
  ray = cb0.forward.xyz + ndc.x * cb0.right.xyz + ndc.y * cb0.up.xyz;
  vec3 p = cb0.camera.xyz + ray * mix(from, to, place.z);

  float density = cb0.air.x * exp(-max(p.y - cb0.air.z, 0.0) * cb0.air.y);
  density *= smoke(p);
  // Clear air near the camera keeps a veil off the characters close to it.
  if (cb0.shape.y > 0.0) density *= smoothstep(0.0, 2.0 * cb0.shape.y, middle);
  vec3 light = cb0.ambient.rgb + sunLight(ray, from, to, middle, view, keep > 0.0 ? 2 : 6, place.z);
#if SUN_MAPS
  light += localLights(p, uv, middle, to - from);
#else
  light += localLights(p, uv, middle, to - from, view);
#endif
  if (cb0.beam.r + cb0.beam.g + cb0.beam.b > 0.0) {
    light += cb0.beam.rgb * (waveShare(p, cb0.beamDirection.xyz) *
                             phase(dot(cb0.beamDirection.xyz, view)));
  }
  vec4 now = vec4(light * density, density * cb0.across.w);
  if (keep > 0.0) {
    last.rgb = max(last.rgb + gained * density, vec3(0.0));
    now = mix(now, last, keep);
  }
  imageStore(scatter, id, now);
}
