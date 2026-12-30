// The numbers that both sides of the part `Game` share.

/// The name of the part in a mod's program.
const gamePart = 'game';

// The calls of the part. Call 0, the step, is the frame of the game.

/// Gives the directory's address, which is the first value of the input.
const bindCall = 1;

/// A new Lua state is there. Returns the names of the mod's functions.
const luaCall = 2;

/// A script calls a function of the mod.
const functionCall = 3;

/// The frame is done.
const shownCall = 4;
const saveCall = 5;
const restoreCall = 6;

/// The directory's slots of one [Block].
const blockSlots = 3;

// The blocks by their place in the directory.
const frameBlock = 0;

/// The values of a request or the results of a call, from the mod.
const toHostBlock = 1;

/// The answer to a request or the values of a call, from Lectern.
const toModBlock = 2;

/// The orders since Lectern last carried them out.
const ordersBlock = 3;

/// The rows of [playingBlock], [turnsBlock] and [posesBlock] that the mod
/// changed since then.
const changesBlock = 4;
const agentsBlock = 5;
const valuesBlock = 6;
const playingBlock = 7;
const turnsBlock = 8;
const posesBlock = 9;
const bonesBlock = 10;

/// Whether the game lets a character on each triangle of the walk boxes that
/// the mod asked for, a byte each.
const walksBlock = 11;
const blockCount = 12;

/// The slot that goes up when any block has moved.
const movedSlot = blockCount * blockSlots;
const directorySlots = movedSlot + 1;

// The frame's facts, in words. The pressed keys and the events follow.
const frameSeconds = 0;
const frameClock = 1;
const frameNumber = 2;
const frameTravelRight = 3;
const frameTravelDown = 4;

/// Whether there is a pad, and its state as the game reads it.
const framePad = 5;
const framePadButtons = 6;
const framePadLeftX = 7;
const framePadLeftY = 8;
const framePadRightX = 9;
const framePadRightY = 10;
const framePadTriggers = 11;
const frameKeyCount = 12;
const frameEventCount = 13;
const frameKeys = 16;
const maxKeys = 64;
const frameEvents = frameKeys + maxKeys;
const maxEvents = 64;
const frameWords = frameEvents + maxEvents;

// A row of an agent, in words. Seven numbers are a place and a turn, x, y, z
// and x, y, z, w.
const agentWorld = 0;
const agentFlags = 7;

/// The number of the agent that holds it, or -1.
const agentParent = 8;
const agentLocal = 9;

/// The speed of its scene, 0 in a paused one.
const agentSceneSpeed = 16;
const agentWords = 20;
const agentExists = 1, agentHidden = 2, agentShown = 4;

/// The row of a watched value, its kind and its number.
const valueKind = 0;
const valueNumber = 1;
const valueWords = 2;
const valueNone = 0, valueIsNumber = 1, valueIsFlag = 2, valueIsOther = 3;

// The row of something that plays.
const playTime = 0;
const playLength = 1;
const playSpeed = 2;
const playWeight = 3;
const playVolume = 4;
const playFlags = 5;

/// Goes up when Lectern gives the row to another one.
const playUse = 6;

/// The words from [playTime] to [playVolume] that the mod changed, a bit each.
const playChanged = 7;
const playWords = 8;
const playActive = 1, playFinished = 2;

/// The row of a turn, its angle and its axis.
const turnAngle = 0, turnX = 1, turnY = 2, turnZ = 3, turnChanged = 4;
const turnWords = 8;

/// The first word of a pose says that it changed. Four words for each joint
/// follow.
const poseWords = 4;

/// The matrix of a bone by columns. The last word is 0 without a pose.
const boneWords = 16;

// The kinds of rows in the list of changes, above the row's number.
const changedPlaying = 0, changedTurn = 1, changedPose = 2;
const changeShift = 4;

/// An order is its number, its words and then the values.
enum GameOrder {
  /// Gives a text a number.
  text,
  place,
  placeLocal,
  setNumber,
  setFlag,
  setColour,
  setVector,
  setText,
  clear,

  /// Sets a value of the agent's own, which stays after the mod.
  give,
  show,
  vanish,
  fade,
  lightLike,
  bakedLight,
  keepPlace,
  fadeTo,
  fadeOut,
  end,
  letGo,
  onPart,
  loops,
  sound,
  loudness,
  screen,
  holdPointer,
  movesCamera,
  joinLights,
  log,
}

enum GameRequest {
  /// Makes a block larger.
  grow,

  /// Carries out the orders and fills the facts again.
  refresh,
  about,
  seed,
  agent,
  agentsOf,
  children,
  watch,
  readAgent,
  readAgents,
  watchValue,
  readValue,
  readShown,
  play,
  playing,
  clip,
  turn,
  pose,
  clipPath,
  skeleton,
  bone,
  readBones,
  readAhead,
  walkPlaces,
  space,
  spaceOfBytes,
  spaceParts,
  prepareSpace,
  takeSpace,
  callFunction,
  picture,
  sceneOf,
  meshBox,
  lineClip,
  clipPose,
}
