// The waves of a look's water in both seasons. It needs litNoise
// (lit_texels.glsl).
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
// around the mirror image of the sun and end 30 degrees from it. The cells grow
// with the distance to stay at [pixel] or above, in steps that change cell by
// cell.
vec2 glitter(vec2 at, float time, float pixel) {
  float level = max(log2(pixel * 16.0 * 1.3), 0.0);
  vec2 coarse = floor(at * 16.0 / exp2(floor(level) + 1.0));
  float cells = 16.0 / exp2(floor(level + litNoise(coarse)));
  vec2 cell = mod(floor(at * cells), 16.0);
  float lean = litNoise(cell + 3.0), turn = litNoise(cell.yx + 31.0), speed = litNoise(cell + 57.0);
  float angle = 6.2831 * turn + time * (0.5 + speed) * (turn > 0.5 ? 1.0 : -1.0);
  return vec2(cos(angle), sin(angle)) * (0.27 * lean * sqrt(lean));
}

