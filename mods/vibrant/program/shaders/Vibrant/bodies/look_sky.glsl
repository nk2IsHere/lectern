// The sky of a build-time mod's look, a smooth colour for each direction of
// the view (mcsm_look's sky_paint.dart, whose rows a test keeps equal). The
// colours are linear light. Everything that shows the sky reads it here, thus
// the haze over things far away ends in the colour behind them. The look's own
// folder holds a copy of this file, which a test keeps equal.
uniform LookSky {
  // rgb the colour above, w the height over the horizon in which the colours
  // blend, as the sine of its angle
  vec4 zenith;
  // rgb the colour at the horizon, w the share of the shipped sky that the
  // colours replace
  vec4 horizon;
  // rgb the colour at the horizon on the side of the sun, w its strength
  vec4 warm;
  // x the power by which that colour falls off around the sun's azimuth, y its
  // height over the horizon, z the haze per metre and w the distance from which
  // things take it
  vec4 band;
  // xyz the direction to the disc of the sun or the moon, zeros without one, w
  // the strength of its halo
  vec4 disc;
  // rgb the colour of the halo, w its size
  vec4 halo;
  // rgb the factors of the colours of the disc, w the brightness of the stars
  vec4 square;
  // rgb the sides of the clouds in the light, w 1 where the look draws the
  // clouds
  vec4 cloudSun;
  // rgb the sides in the shade and the underside, w half the side of the square
  // that the dome draws for a disc without a mesh in its place, or 0
  vec4 cloudShade;
}
skyBlock;

// The colour of the halo in direction [view]. One lobe is at the edge of the
// disc, dark enough to leave its square clear, and two are wide.
vec3 skyHalo(vec3 view) {
  if (skyBlock.disc.w <= 0.0) return vec3(0.0);
  float off = (1.0 - dot(view, skyBlock.disc.xyz)) / (skyBlock.halo.w * skyBlock.halo.w);
  float glow = 0.35 * exp(-260.0 * off) + 0.22 * exp(-28.0 * off) + 0.08 * exp(-5.0 * off);
  // Below the horizon the ground is in front of it.
  return skyBlock.halo.rgb * (skyBlock.disc.w * glow * smoothstep(-0.15, 0.02, view.y));
}

// The share of the sun's side of the sky in direction [view], which falls off
// around the horizon. A sun straight above has no side.
float skySide(vec3 view) {
  float level = length(skyBlock.disc.xz) * length(view.xz);
  float facing = 0.5 + 0.5 * dot(view.xz, skyBlock.disc.xz) / max(level, 0.0001);
  return pow(max(facing, 0.0), skyBlock.band.x) * smoothstep(0.0, 0.5, length(skyBlock.disc.xz));
}

// The colour of the sky in direction [view] without the halo.
vec3 skyColour(vec3 view) {
  float high = max(view.y, 0.0);
  vec3 colour = mix(skyBlock.zenith.rgb, skyBlock.horizon.rgb, exp(-high / skyBlock.zenith.w));
  float up = high / skyBlock.band.y;
  return mix(colour, skyBlock.warm.rgb, skyBlock.warm.w * skySide(view) * exp(-up * up));
}

vec3 skyOf(vec3 view) { return skyColour(view) + skyHalo(view); }

// The square of the disc in direction [view], which the dome draws where the
// scene's own disc stands elsewhere. Three squares have the tones of the
// original sun. Alpha is 1 inside of it.
vec4 skySquare(vec3 view) {
  if (skyBlock.cloudShade.w <= 0.0) return vec4(0.0);
  vec3 to = skyBlock.disc.xyz;
  vec3 across = normalize(vec3(to.z, 0.0, -to.x) + vec3(0.00001, 0.0, 0.0));
  vec2 at = vec2(dot(view, across), dot(view, cross(to, across))) / max(dot(view, to), 0.0001);
  float far = max(abs(at.x), abs(at.y)) / skyBlock.cloudShade.w;
  if (dot(view, to) <= 0.0 || far > 1.0) return vec4(0.0);
  vec3 tone = far < 0.5 ? vec3(1.0, 1.0, 0.75) : far < 0.75 ? vec3(1.0, 0.98, 0.45) : vec3(1.0, 0.72, 0.12);
  return vec4(tone * skyBlock.square.rgb, 1.0);
}

// The share of the sky's colour that a thing takes [away] metres from the
// camera.
float skyHaze(float away) { return 1.0 - exp(-max(away - skyBlock.band.w, 0.0) * skyBlock.band.z); }

// A factor close to 1 that differs from pixel to pixel by a step of the
// scene's colours, whose smooth change would show bands otherwise. They have 6
// bits for red and green and 5 for blue.
vec3 skyGrain(vec2 pixel) {
  float noise = fract(52.9829189 * fract(dot(floor(pixel), vec2(0.06711056, 0.00583715))));
  return 1.0 + (noise - 0.5) * vec3(0.0156, 0.0156, 0.0312);
}

// How solid the look draws a cloud at [place] seen from [eye]. Close to the
// camera and from above it is 0, where a cloud would hide the scene. The cloud
// has its shipped alpha there, which ends at its top.
float skySolid(vec3 place, vec3 eye) {
  return smoothstep(25.0, 70.0, distance(place, eye)) * smoothstep(0.0, 8.0, place.y - eye.y);
}

// The light on the side of a cloud at [place] seen from [eye], in the colour
// of the sky's light. A cloud is a set of blocks with flat sides, whose own
// normals the meshes round off.
vec3 skyCloud(vec3 place, vec3 eye) {
  vec3 side = normalize(cross(dFdx(place), dFdy(place)));
  vec3 ray = place - eye;
  if (dot(side, ray) > 0.0) side = -side;
  vec3 view = normalize(ray);
  // The sides of the sun's half are the bright ones. From below they are the
  // thin bright edges of a cloud.
  float lit = abs(side.y) > 0.7 ? step(0.0, side.y) : 0.7 + 0.3 * clamp(dot(side.xz, skyBlock.disc.xz) * 2.0, -1.0, 1.0);
  vec3 colour = mix(skyBlock.cloudShade.rgb, skyBlock.cloudSun.rgb, lit);
  // A low sun shines from below the clouds. It colours the undersides on its
  // side of the sky and the sides that face it.
  float low = skyBlock.warm.w * (1.0 - smoothstep(0.2, 0.6, skyBlock.disc.y)) * skySide(view);
  colour = mix(colour, skyBlock.warm.rgb, low * mix(0.75, 0.35, lit));
  // The light around the disc comes through.
  colour += skyHalo(view) * 0.6;
  return colour;
}
