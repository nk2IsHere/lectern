// The numbers that both sides of the part `Look` share.

/// The name of the part in a mod's program.
const lookPart = 'look';

// The calls of the part. Each may write orders. Call 0, the step, is not in
// use, as a step's output cannot grow.

/// Gives the values that stay for the whole run.
const lookBindCall = 1;
const lookOptionsCall = 2;

/// A frame begins. Its facts are those from [shotScene] on.
const lookFrameCall = 3;

// The calls with the facts of [LookFacts].
const lookSceneCall = 4;
const lookBeforeOpaqueCall = 5;
const lookAfterOpaqueCall = 6;
const lookBeforePostCall = 7;
const lookComposeCall = 8;

/// The values of the surfaces, and the light, the baked light or the sky of a
/// scene.
const lookSurfacesCall = 9;
const lookLightCall = 10;
const lookBakedCall = 11;
const lookSkyCall = 12;
const lookGradeCall = 13;

// The facts of [lookFrameCall], in words of 64 bits.
const shotScene = 0;
const shotAgent = 1;

/// The place and the turn of the game's camera, seven numbers.
const shotCamera = 2;

/// The count of the values of the camera that the mod asked for. They follow.
const shotKeyCount = 9;
const shotKeys = 10;

/// The facts of a frame for the calls that add passes, in words of 64 bits.
abstract final class LookFacts {
  static const scene = 0, width = 1, height = 2, step = 3;
  static const exposureStops = 4, gradingStops = 5;
  static const flags = 6;

  /// The textures of the frame that are there, a bit for each [FrameInput].
  static const roles = 7;

  /// The camera: its place, its axes to the right, up and forward and four
  /// numbers.
  static const position = 8, right = 11, up = 14, forward = 17, lens = 20;
  static const lensNumbers = 4;

  static const keyColour = 24, keyDirection = 27;
  static const cascades = 30, cascadeLayers = 31;
  static const shadowBias = 32, disc = 35, fogColour = 38;
  static const fogDensity = 41, fogStart = 42, fogOpacity = 43;
  static const ambient = 44, tint = 47, mask = 51;

  /// The light of the scene on its own dome, and the rows of the sky.
  static const skyLight = 55, sky = 56;
  static const skyRows = 36;
  static const lampCount = sky + skyRows;

  /// The lamps follow with [lampNumbers] numbers each.
  static const lamps = lampCount + 1;
  static const lampNumbers = 16;
  static const mostLamps = 128;
  static const words = lamps + mostLamps * lampNumbers;

  // The bits of [flags].
  static const displayValues = 1, displayOutput = 2, extendedRange = 4;
  static const reset = 8, listing = 16, placed = 32;
  static const hasLightList = 64, hasLamps = 128, hasSunMaps = 256;
  static const hasSky = 512, skyCovers = 1024, skyHazes = 2048;
}

// The words at the start of each answer. The orders follow.

/// The version of the surfaces, or -1 without any, and that of their table.
const answerSurfaces = 0;
const answerTable = 1;

/// The version of the grading, or -1 without one.
const answerGrade = 2;

/// The text of the entry whose values the frame has, or -1.
const answerEntry = 3;

/// The word after the orders, where the values of the calls for a light and
/// the like begin.
const answerValues = 4;
const answerWords = 5;

/// An order is its number, the count of its words and then these. A name is
/// the number of a text, and a texture or a storage the number that the mod
/// gave it.
enum LookOrder {
  /// Gives a text a number.
  text,

  /// Gives a texture that belongs to no target a number.
  texture,

  /// Gives a storage that belongs to no buffer a number.
  storage,

  /// Gives a block with bytes that never change a number.
  keptBlock,

  /// Forgets a texture, a storage or a kept block with its bytes.
  forget,

  /// Uses a buffer in this frame. Its bytes are there when they are new.
  buffer,

  // Those before give numbers or bytes that stay, also from a call that threw.
  target,
  volume,
  storageTarget,
  takeLinear,

  /// Uses the texture or the image of the exposure in this frame.
  exposure,
  block,
  draw,
  instances,
  dispatch,
  warn,
}

/// The first numbers of textures are those of the frame's own ones.
const firstTexture = 32;

/// The kinds of a [LookOrder.texture] and of a [LookOrder.storage].
const targetKind = 0, constantKind = 1, bytesKind = 2;
const imageKind = 0, exposureImageKind = 1, inlineKind = 2, bufferKind = 3;

// The target of a draw besides the number of a texture.
const intoCompose = -1, intoNothing = -2;

// How a draw goes over its target.
const drawReplaces = 0, drawAdds = 1, drawCovers = 2;

// A block is the text of its role's name, or one of these that Lectern made.
const lightListBlock = -1, lampsBlock = -2, sunMapsBlock = -3;

/// The number of the first block that keeps its bytes. The next ones count
/// down.
const firstKeptBlock = -16;

/// The length of bytes that stand at an address behind it, as a flag.
const atAddress = 1 << 40;

enum LookRequest {
  /// The text with a number, which the facts have for the first time.
  text,

  /// The names of the visible agents.
  shownAgents,

  /// The meshes that the scene draws, with their places.
  meshes,

  /// The folder of the scene's files.
  folder,

  /// The bytes of the scene's own file and of those of its meshes.
  fileSizes,

  /// Reads meshes in an isolate of Lectern, or at once. The answer is the
  /// address of the mail that gets them.
  geometry,
}
