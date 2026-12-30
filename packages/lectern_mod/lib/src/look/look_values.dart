import 'grade.dart';
import 'lights.dart';
import 'look_wire.dart';
import 'sky_colours.dart';
import 'surfaces.dart';

// The values of a look on their way over the border. A function writes the
// values of its argument, or reads them without one, by the kind of the wire.

// alloc-cold: a change of the look
SurfaceValues surfaceValues(LookWire w, SurfaceValues? v) => SurfaceValues(
  listed: w.flag(v?.listed),
  shipped: w.flag(v?.shipped),
  glows: w.flag(v?.glows),
  metalness: w.number(v?.metalness),
  brightRoughness: w.number(v?.brightRoughness),
  darkRoughness: w.number(v?.darkRoughness),
  relief: w.number(v?.relief),
  inverted: w.flag(v?.inverted),
  subsurface: w.number(v?.subsurface),
  emissive: w.number(v?.emissive),
  emissiveFrom: w.number(v?.emissiveFrom),
  emissiveArea: w.maybe(v?.emissiveArea, w.numbers),
  water: w.maybe(v?.water, (v) => _water(w, v)),
  glass: w.maybe(v?.glass, (v) => _glass(w, v)),
  lamp: w.maybe(v?.lamp, (v) => lampValues(w, v)),
  steps: w.integer(v?.steps),
  hidden: w.flag(v?.hidden),
  mixed: w.flag(v?.mixed),
  sky: SkyPart.values[w.integer(v?.sky.index)],
  lamplight: w.number(v?.lamplight),
  dust: w.flag(v?.dust),
  nearer: w.number(v?.nearer),
  lower: w.number(v?.lower),
);

// alloc-cold: a change of the look
LampValues lampValues(LookWire w, LampValues? v) => LampValues(
  colour: w.numbers(v?.colour),
  strength: w.number(v?.strength),
  reach: w.number(v?.reach),
  at: w.maybe(v?.at, w.number),
  always: w.flag(v?.always),
  beam: w.flag(v?.beam),
  glow: w.flag(v?.glow),
);

// alloc-cold: a change of the look
WaterValues _water(LookWire w, WaterValues? v) => WaterValues(
  depth: w.number(v?.depth),
  waves: w.number(v?.waves),
  scale: w.number(v?.scale),
  refraction: w.number(v?.refraction),
  roughness: w.number(v?.roughness),
  texture: w.number(v?.texture),
  deep: w.number(v?.deep),
  glitter: w.number(v?.glitter),
  streams: w.flag(v?.streams),
);

// alloc-cold: a change of the look
GlassValues _glass(LookWire w, GlassValues? v) => GlassValues(
  reflectance: w.number(v?.reflectance),
  refraction: w.number(v?.refraction),
  shadow: w.number(v?.shadow),
);

// alloc-cold: a change of the look
SurfaceTable surfaceTable(LookWire w, SurfaceTable? v) => SurfaceTable(
  fallback: surfaceValues(w, v?.fallback),
  materials: w.all(
    v?.materials,
    (e) => (w.all(e?.$1, w.text), surfaceValues(w, e?.$2)),
  ),
  meshes: w.all(v?.meshes, (e) => (w.all(e?.$1, w.text), lampValues(w, e?.$2))),
);

// alloc-cold: a change of the look
BounceLight _bounce(LookWire w, BounceLight? v) => BounceLight(
  probes: w.texture(v?.probes),
  irradiance: w.texture(v?.irradiance),
  distance: w.texture(v?.distance),
  cells: w.texture(v?.cells),
  sides: w.texture(v?.sides),
  sidesLamps: w.texture(v?.sidesLamps),
);

// alloc-cold: a change of the look
BakedSceneLight bakedLight(LookWire w, BakedSceneLight? v) => BakedSceneLight(
  sun: w.numbers(v?.sun),
  zenith: w.numbers(v?.zenith),
  horizon: w.numbers(v?.horizon),
  ground: w.numbers(v?.ground),
  toward: w.maybe(v?.toward, w.numbers),
  sideOfScene: w.flag(v?.sideOfScene),
  shade: w.number(v?.shade),
  bounce: w.number(v?.bounce),
  most: w.number(v?.most),
  lamps: w.number(v?.lamps),
  faces: w.number(v?.faces),
  sky: w.number(v?.sky),
  highlights: w.number(v?.highlights),
  relief: w.number(v?.relief),
  through: w.number(v?.through),
  leafDepth: w.number(v?.leafDepth),
  unlit: w.number(v?.unlit),
  skinShade: w.number(v?.skinShade),
  skinLevels: w.number(v?.skinLevels),
  skinTint: w.number(v?.skinTint),
  faceShade: w.number(v?.faceShade),
  cells: w.number(v?.cells),
  lampCells: w.number(v?.lampCells),
  lampStep: w.number(v?.lampStep),
  blocks: w.number(v?.blocks),
  blocksTint: w.numbers(v?.blocksTint),
  faceBlocks: w.number(v?.faceBlocks),
  rig: w.number(v?.rig),
  mist: w.number(v?.mist),
  mistShare: w.number(v?.mistShare),
  rich: w.number(v?.rich),
  ownHue: w.number(v?.ownHue),
  waterGlow: w.number(v?.waterGlow),
  warmth: w.number(v?.warmth),
  reach: w.number(v?.reach),
  lampHue: w.number(v?.lampHue),
  cast: w.number(v?.cast),
  occlusion: w.number(v?.occlusion),
  skinOcclusion: w.number(v?.skinOcclusion),
  key: w.maybe(v?.key, w.numbers),
  around: w.maybe(v?.around, (v) => _bounce(w, v)),
  water: w.numbers(v?.water),
  waterDepth: w.number(v?.waterDepth),
  caustics: w.number(v?.caustics),
  causticCells: w.number(v?.causticCells),
  causticSpeed: w.number(v?.causticSpeed),
);

// alloc-cold: a change of the look
SurfaceLight surfaceLight(LookWire w, SurfaceLight? v) => SurfaceLight()
  ..sun = w.number(v?.sun)
  ..lamps = w.number(v?.lamps)
  ..ambient = w.numbers(v?.ambient)
  ..lampsTint = w.maybe(v?.lampsTint, w.numbers)
  ..sunTint = w.numbers(v?.sunTint)
  ..rig = w.number(v?.rig)
  ..sunHeight = w.number(v?.sunHeight)
  ..sunTurn = w.number(v?.sunTurn)
  ..emissive = w.number(v?.emissive)
  ..blocks = w.number(v?.blocks)
  ..faceBlocks = w.number(v?.faceBlocks)
  ..edge = w.number(v?.edge)
  ..cells = w.number(v?.cells)
  ..lampCells = w.number(v?.lampCells)
  ..lampStep = w.number(v?.lampStep)
  ..skinShade = w.number(v?.skinShade)
  ..skinLevels = w.number(v?.skinLevels)
  ..skinOcclusion = w.number(v?.skinOcclusion)
  ..faces = w.number(v?.faces)
  ..zenith = w.numbers(v?.zenith)
  ..horizon = w.numbers(v?.horizon)
  ..ground = w.numbers(v?.ground)
  ..sky = w.number(v?.sky)
  ..highlights = w.number(v?.highlights)
  ..through = w.number(v?.through)
  ..reflectance = w.number(v?.reflectance)
  ..bloomFrom = w.number(v?.bloomFrom)
  ..skyline = w.number(v?.skyline)
  ..relief = w.number(v?.relief)
  ..occlusion = w.number(v?.occlusion)
  ..caustics = w.number(v?.caustics)
  ..causticCells = w.number(v?.causticCells)
  ..causticSpeed = w.number(v?.causticSpeed)
  ..causticsBelow = w.number(v?.causticsBelow)
  ..water = w.numbers(v?.water)
  ..waterDepth = w.number(v?.waterDepth)
  ..airEnd = w.number(v?.airEnd)
  ..airSky = w.number(v?.airSky)
  ..bounce = w.maybe(v?.bounce, (v) => _bounce(w, v));

// alloc-cold: a change of the look
SkyColours skyColours(LookWire w, SkyColours? v) => SkyColours(
  zenith: w.numbers(v?.zenith),
  horizon: w.numbers(v?.horizon),
  blend: w.number(v?.blend),
  share: w.number(v?.share),
  warm: w.numbers(v?.warm),
  warmShare: w.number(v?.warmShare),
  warmPower: w.number(v?.warmPower),
  warmHeight: w.number(v?.warmHeight),
  haze: w.number(v?.haze),
  hazeFrom: w.number(v?.hazeFrom),
  halo: w.numbers(v?.halo),
  haloStrength: w.number(v?.haloStrength),
  haloSize: w.number(v?.haloSize),
  disc: w.numbers(v?.disc),
  stars: w.number(v?.stars),
  clouds: w.flag(v?.clouds),
  cloudSun: w.numbers(v?.cloudSun),
  cloudShade: w.numbers(v?.cloudShade),
  scene: w.text(v?.scene),
  sceneLight: w.number(v?.sceneLight),
);

// alloc-cold: a change of the look
LookGrade lookGrade(LookWire w, LookGrade? v) => LookGrade(
  share: w.number(v?.share),
  contrast: w.number(v?.contrast),
  saturation: w.number(v?.saturation),
  shoulder: w.number(v?.shoulder),
  lift: w.numbers(v?.lift),
);
