// The web of light that waves bundle on the ground, for the place [at] of the
// water's surface that the light came through. Bright lines run between
// slowly moving cells. 0 is the shade between the lines.
#ifndef CAUSTIC_WEB
#define CAUSTIC_WEB unpackUnorm4x8(Scene.lookCaustics)
#endif
float caustics(vec2 at, float time) {
  vec4 web = CAUSTIC_WEB;
  time *= web.z * 4.0;
  vec2 p = at * web.y * 16.0;
  p += 0.15 * vec2(sin(p.y * 2.3 + time * 0.8), sin(p.x * 2.0 - time * 0.7));
  vec2 cell = floor(p), in01 = p - cell;
  float first = 8.0, second = 8.0;
  for (int i = 0; i < 9; i++) {
    vec2 to = vec2(float(i % 3), float(i / 3)) - 1.0;
    vec2 seed = vec2(litNoise(cell + to), litNoise(cell.yx + to.yx + 43.0));
    vec2 d = to + 0.5 + 0.4 * sin(time * 0.9 + 6.2831 * seed) - in01;
    float d2 = dot(d, d);
    second = d2 < first ? first : min(second, d2);
    first = min(first, d2);
  }
  return 1.0 - smoothstep(0.04, 0.26, sqrt(second) - sqrt(first));
}

// The web turns to its mean where its lines get smaller than a pixel of
// [size].
float causticsAt(vec2 at, float time, float size) {
  float fine = smoothstep(0.03, 0.12, size);
  return fine < 1.0 ? mix(caustics(at, time), 0.3, fine) : 0.3;
}
