import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show KeyMarks;
import 'package:mcsm_particles/gameapp.dart' show ParticleCamera;

import 'constant_block.dart';

/// One agent of the frame's scenes as S2's renderer reads it: its keys
/// (render, material, light and post properties), world transform,
/// visibility and the meshes it draws.
class SceneAgent {
  const SceneAgent({
    required this.name,
    required this.keys,
    required this.position,
    required this.rotation,
    required this.world,
    this.visible = true,
    this.meshes = const [],
    this.bones,
    this.text,
    this.textLine,
    this.keysVersion,
    this.keysSet,
    this.keyMarks,
    TextureSwaps? textures,
  }) : _textures = textures;
  final String name;
  final KeyValue keys;

  /// A number that changes whenever any of [keys] may answer differently
  /// (the runtime's property clock for the agent's sets and their parents);
  /// null when the source can't tell, which turns off the frame's caches
  /// of key-derived values for the agent.
  final int? keysVersion;

  /// What [keys] answers from (the agent's property set), when the source
  /// can tell: a cache by name holds only while it is the same object, as
  /// another scene may have an agent of the same name and version.
  final Object? keysSet;

  /// The changes of [keys] by key name (PropKeys.named), when the source
  /// can tell: a key whose mark is at or below a tick reads as it did at
  /// that tick.
  final KeyMarks? keyMarks;

  /// World position and unit rotation quaternion (x, y, z, w).
  final List<double> position, rotation;

  /// The world matrix (16 floats, column-major as the runtime keeps it).
  final Float32List world;

  /// Whether the agent draws ("Runtime: Visible" and not hidden).
  final bool visible;

  /// The mesh stems it draws (`meshes/<stem>.glb`).
  final List<String> meshes;

  /// The skinning matrices of a skinned mesh's bone palette ([palette]:
  /// its joints' symbols, 16 hex digits, in the mesh's order): per bone the
  /// three rows of the 3 × 4 matrix taking the mesh's bind pose to the
  /// agent's root space as posed now, as CS_ApplySkinning reads them; null
  /// for an agent without a skeleton. The list may be refilled once the
  /// rows have changed twice: a reader that keeps them copies them.
  final Float32List? Function(List<String> palette)? bones;

  /// A Text2 agent's string as the game resolved it this frame (its dialog
  /// text or `Text String`); null for an agent without text.
  final String? text;

  /// The playback fraction of the subtitle line the text shows
  /// (`textLineProgress`); null when no line is linked.
  final double? textLine;

  /// The agent's texture swaps (the Shader* calls and chores' texture
  /// values); null while none touched it.
  TextureSwaps? get textures => _textures;
  final TextureSwaps? _textures;

  /// This agent as it is now, for a holder across frames (a scene's
  /// warm-up): a source that keeps its agents from frame to frame and
  /// changes them in place gives a copy.
  SceneAgent get frozen => this;

  /// The agent's number among the agents that its source holds, from 0, or
  /// −1 when the source does not number its agents. The number of an agent
  /// that the source let go may be given to another agent.
  int get id => -1;

  /// A number that changes whenever [world] may change, or −1 when the
  /// source cannot know.
  int get placeVersion => -1;

  /// A number that changes whenever the rows that [bones] gives and the
  /// joints of [jointTable] may change, or −1 when the source cannot know.
  int get poseVersion => -1;

  /// The rows of [bones] in place in the agent's table by joint, or null
  /// when the source keeps no such table.
  SkinTable? get skinTable => null;

  /// The posed joints of the agent's skeleton in its root space, without
  /// the rest pose's inverse, for meshes that carry their own inverse bind
  /// matrices (S1's rigs); null for an agent without a skeleton.
  JointTable? get jointTable => null;

  /// The walk of [FrameSource.agents] that last made this agent's values,
  /// for a source that is a [ChangedAgents], else −1.
  int get madeAt => -1;
}

/// A frame source whose walk of its agents makes again only the values of
/// the agents that changed. The others keep last walk's values.
abstract interface class ChangedAgents {
  /// The count of walks of [FrameSource.agents] so far.
  int get walks;

  /// Adds to [out] the agents whose values a walk after walk [since] made,
  /// some of them more than once. Returns false and adds none when a walk
  /// after [since] made every agent's values or the walks are no longer
  /// kept.
  bool changedSince(int since, List<SceneAgent> out);
}

/// The skinning rows of an agent's skeleton by joint, the rows that
/// [SceneAgent.bones] copies in a palette's order.
abstract interface class SkinTable {
  /// Makes the rows of [palette]'s joints as posed now. Returns the place of
  /// each joint in [rows], −1 for a joint that the skeleton lacks, or null
  /// for an agent without a pose, whose rows are the identity's.
  Int32List? posePalette(List<String> palette);

  /// The rows by place, three rows of four floats a joint, as
  /// [posePalette] last made them. The table is refilled at the next pose.
  Float32List get rows;
}

/// The posed joints of an agent's skeleton in its root space, 16 floats a
/// joint in Matrix4's order, as the build's joint rows hold them. Readers
/// compute from them in place.
abstract interface class JointTable {
  /// Poses [palette]'s joints now. Returns each joint's index in [joints]
  /// from [jointsAt], −1 for a joint that the skeleton lacks, or null for an
  /// agent without a pose, whose joints are the identity.
  Int32List? poseJoints(List<String> palette);

  /// The joints as [poseJoints] last posed them. The table is refilled at
  /// the next pose.
  Float32List get joints;

  /// The first float of the agent's joint 0 in [joints].
  int get jointsAt;

  /// A number that changes whenever the joints may change.
  int get jointsVersion;
}

/// One agent's texture instances as the game left them: the texture each
/// material input draws in place of its own ([textureFor], by the input's
/// own texture stem) and whether the batches drawing a texture are hidden.
/// The verbs' and inventory's icons are ShaderOverrideTexture swaps of
/// their meshes' placeholder textures. [ORACLE2 ep201 BeaconTown free walk:
/// the statue's Look At eye, the bone's inventory icon]
abstract interface class TextureSwaps {
  /// The stem drawn in place of [stem] (itself when not swapped).
  String textureFor(String stem);

  /// Whether the batches drawn with [stem] are hidden.
  bool hidden(String stem);

  /// Counts the changes to these swaps: the same object at the same version
  /// swaps the same (a draw made under them is kept).
  int get version;
}

/// The camera the frame shows: its agent and keys, world placement, field
/// of view (degrees, the game's) and clip planes.
class CameraState {
  const CameraState({
    required this.agent,
    required this.keys,
    required this.position,
    required this.rotation,
    required this.fovDegrees,
    required this.near,
    required this.far,
    this.game,
  });
  final String agent;
  final KeyValue keys;
  final List<double> position, rotation;

  /// The game's own camera when a mod or a developer moved the drawn one away
  /// from it, else null.
  final CameraState? game;
  bool get moved => game != null;
  final double fovDegrees, near, far;
}

/// What one S2 frame is built from: the shown camera, the scene agent's
/// keys, every agent of the frame's scenes, and the frame's time step.
/// The headless session and the player's replica both supply it.
abstract interface class FrameSource {
  CameraState? get camera;

  /// The scene agent's keys (fog, post, HBAO and glow settings).
  KeyValue get sceneKeys;
  List<SceneAgent> get agents;

  /// The frame's game-time step in seconds (scaled by the time scale).
  double get step;

  /// A prop file's keys, its parents' included (a VFX group's entries,
  /// `module_vfx_group.prop`'s defaults); null when the slice lacks it.
  KeyValue? propKeys(String file);

  /// The game's prefs (`GetPreferences`: the Options menu's "Render - …"
  /// choices); null when the source has none.
  GamePrefs? get prefs;
}

/// A frame source that gives the file of the scene that it shows.
abstract interface class SceneFileSource {
  /// The shown scene's file, such as `adv_forestTreehouse.scene`, or null
  /// when the source shows the slice's only scene.
  String? get scene;

  /// False for a source that lists a scene before the game places its agents.
  /// The places of its agents must not be kept for the scene.
  bool get placed;
}

/// A frame source whose shown scene may have Enlighten data: what the
/// session's Enlighten update hands the renderer each frame
/// (formats/s2/enlighten.md "The renderer's contract").
abstract interface class EnlightenSource {
  /// The shown scene's systems with this frame's solve, in the scene's
  /// order; empty when the scene has none or Enlighten is off (render
  /// feature 11 disabled: the exe then binds no map).
  List<EnlightenMap> get enlightenMaps;

  /// Probe-lit [agent]'s probe SH this frame: 24 floats, the scene's probe
  /// file's SH at its point, then the Enlighten probes' (zeros while
  /// Enlighten is off), each R, G, B × the four L1 coefficients as
  /// BufferLightAmbient holds them; null when it is not probe-lit or the
  /// scene has no probes.
  Float32List? probeSH(String agent);

  /// The shadowed point and spot lights whose Enlighten duster pass is due
  /// this frame (formats/s2/enlighten.md "The duster pass"); empty: none.
  List<EnlightenDusterRequest> get dusterRequests;
}

/// A light whose duster pass is due: its agent, the update it is due at
/// (EnlightenDusters.frame, which its result names), and each system's
/// input points (8 floats a point: position, w 1, then normal, w 0), which
/// stay the same objects while the scene is open. A source may keep the
/// object and move [at] from frame to frame.
class EnlightenDusterRequest {
  EnlightenDusterRequest(this.scene, this.light, this.at, this.points);
  final String scene, light;
  int at;
  final List<Float32List> points;
}

/// One Enlighten system's output: its name Symbol (16 hex digits, as a
/// mesh's `Render Scene Enlighten Data` names it), size and texels (two
/// RGBA8 layers, irradiance then direction, rows top first). A source may
/// keep the object and change it in place from frame to frame.
class EnlightenMap {
  EnlightenMap(this.system, this.width, this.height, this.texels);
  String system;
  int width, height;
  Uint8List texels;

  /// A number that the source gives the same texel bytes again under. A map
  /// with the version of an earlier map holds the same bytes, and −1 says
  /// nothing about them.
  int version = -1;
}

/// The game's prefs as the renderer reads them.
/// A frame source that also draws S1's particle emitters.
abstract interface class ParticleSource {
  /// This frame's buckets filled toward [camera] (the Telltale frame), in
  /// emitter order; an emitter that doesn't draw has none.
  List<ParticleBucket> particles(ParticleCamera camera);
}

/// One emitter's bucket this frame: its quads (six vertices each, in the
/// meshes' 72-byte vertex layout with z negated) and how it draws: [texture] the atlas file in the slice's
/// `textures/` (null: white), [additive] (blend modes 5 Add and 8 AlphaAdd),
/// [softDepth] (`Emitter - Soft Depth Test`), [streak] (drawn after the
/// sprite buckets).
class ParticleBucket {
  ParticleBucket({
    required this.key,
    required this.texture,
    required this.additive,
    required this.softDepth,
    required this.streak,
    required this.count,
    required this.vertices,
    this.owned = false,
  });

  /// The emitter that the bucket draws. Its draw stays the same object from
  /// frame to frame while only its vertices change.
  final Object key;
  final String? texture;
  final bool additive, softDepth, streak;
  final int count;

  /// The bytes of the [count] quads' vertices.
  final Uint8List vertices;

  /// True for [vertices] in a block reserved for this frame's plan, which
  /// the plan takes as it is.
  final bool owned;
}

abstract interface class GamePrefs {
  /// A number that changes whenever a value may read differently.
  int get version;

  /// [key]'s value as the prefs inherit it; with [own], only a value the
  /// prefs hold themselves (one the player set), else null.
  Object? value(String key, {bool own = false});
}

/// A frame source that also draws UI scenes: each drawn UI scene as its own
/// view (its camera, scene keys and agents), in the exe's drawing order,
/// after the 3D frame's post and before FinalResolve
/// (formats/s2/frame.md "UI scene views").
abstract interface class UiViews {
  List<FrameSource> get uiViews;

  /// The cursor the exe draws over the back buffer after FinalResolve,
  /// null while hidden.
  GameCursor? get cursor;

  /// The screen overlays' quads this frame (the save indicator, the
  /// loading screen and its fade), in drawing order.
  List<ScreenQuad> get screenQuads;
}

/// One quad of Minecraft2.exe's screen overlays (formats/s2/overlays.md):
/// a rectangle of the game's view as fractions of its width and height
/// from its top left, a texture stem (null: a plain colour), the texture's
/// UV rectangle (u0, v0, u1, v1), the colour and the blend (0 opaque,
/// 1 alpha).
class ScreenQuad {
  const ScreenQuad({
    required this.rect,
    this.texture,
    this.uv = const [0, 0, 1, 1],
    this.color = const [1, 1, 1, 1],
    this.blend = 1,
  });
  final List<double> rect, uv, color;
  final String? texture;
  final int blend;

  @override
  String toString() =>
      'ScreenQuad($texture, rect: $rect, uv: $uv, color: $color, '
      'blend: $blend)';
}

/// The game's cursor: its position as a fraction of the window, its
/// texture stem, size in pixels, hotspot offset and colour (Cursor Color).
class GameCursor {
  const GameCursor({
    required this.x,
    required this.y,
    required this.texture,
    required this.size,
    this.offsetX = 0,
    this.offsetY = 0,
    this.color = const [1, 1, 1, 1],
  });
  final double x, y, size, offsetX, offsetY;
  final String texture;
  final List<double> color;
}
