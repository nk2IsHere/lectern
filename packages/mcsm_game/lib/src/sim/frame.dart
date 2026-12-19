// The sim/UI boundary (perf plan C2): what the game sends the player after a
// frame (FrameSnapshot) and what the player sends the game before one
// (FrameInput). Plain data: in one isolate the objects are shared; across
// isolates a SendPort copies them.
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart' show FinalAntiAliasing, ScreenQuad;
import 'package:mcsm_runtime/mcsm_runtime.dart';

import '../ecs/store_tables.dart';
import '../input/input.dart';
import '../input/pad.dart';
import '../scenes/scenes.dart' show GameAgent;
import '../session/session.dart' show CursorLook, TextureOverrides;
import '../ui/overlay.dart';
import 'event_ring.dart' show FrameEventsAt;

/// Whether [scene] is a 3D scene the player hosts (a single-scene slice:
/// its main scene).
bool isHosted3d(SliceIndex slice, String scene) =>
    (_hosted[slice] ??= {})[scene] ??= _isHosted3d(slice, scene);

/// [isHosted3d] by slice and scene name (perf: a lower-cased name and a
/// closure per ask, several a frame).
final _hosted = Expando<Map<String, bool>>('hosted 3d scenes');

bool _isHosted3d(SliceIndex slice, String scene) {
  final lower = scene.toLowerCase();
  if (!slice.isEpisode) return lower == slice.sceneName?.toLowerCase();
  return slice.sceneList.any(
    (s) => s.kind == '3d' && s.name.toLowerCase() == lower,
  );
}

/// The scene's "Scene Render Layer" (0 when unset).
int sceneRenderLayer(SliceIndex slice, String scene) =>
    switch (slice.agentValue(scene, 'Scene Render Layer')) {
      final num n => n.toInt(),
      _ => 0,
    };

/// The exe's scene draw order (see formats/telltale/engine-api/scenes.md,
/// "Drawing"): the active scenes that aren't hidden, by Scene Render Layer,
/// then render priority, then activation (their order in [active]). Indices
/// into [active].
List<int> sceneDrawOrder(
  SliceIndex slice,
  List<({String name, bool hidden, int renderPriority})> active,
) {
  final order = [
    for (final (i, s) in active.indexed)
      if (!s.hidden) (sceneRenderLayer(slice, s.name), s.renderPriority, i),
  ];
  order.sort((a, b) {
    final l = a.$1.compareTo(b.$1);
    if (l != 0) return l;
    final p = a.$2.compareTo(b.$2);
    return p != 0 ? p : a.$3.compareTo(b.$3);
  });
  return [for (final o in order) o.$3];
}

/// The 3D scene the player draws first (the exe's first scene record, the
/// one with the full pass chain): the first 3D scene in [sceneDrawOrder];
/// when every active 3D scene is hidden, the first of them (drawn hidden:
/// only the UI scenes show). A single-scene slice shows its main scene.
///
/// The recap of Ep102 holds two: `adv_previouslyOnMC102` (layer 1, only
/// the hidden Narrator and a camera) and the Ep101 copy SceneLoader added
/// (layer 0), which is drawn first.
String? firstDrawn3dScene(
  SliceIndex slice,
  List<({String name, bool hidden, int renderPriority})> active,
) {
  if (!slice.isEpisode) return slice.sceneName;
  for (final i in sceneDrawOrder(slice, active)) {
    if (isHosted3d(slice, active[i].name)) return active[i].name;
  }
  for (final s in active) {
    if (isHosted3d(slice, s.name)) return s.name;
  }
  return null;
}

/// An active scene as the player reads it.
final class SceneFrame {
  const SceneFrame(
    this.name, {
    required this.hidden,
    required this.renderPriority,
    this.runtimeAgents = const [],
  });

  /// The scene file (`adv_townFair.scene`).
  final String name;
  final bool hidden;
  final int renderPriority;

  /// The scene's live agents the game created at run time (entry indices,
  /// scene order): the player realizes them.
  final List<int> runtimeAgents;
}

/// A live agent: its entry ([SliceAgent.index]), its scene file and the
/// scene's agent priority, which picks the agent that a name finds.
typedef LiveAgent = ({int entry, String scene, int priority});

/// One game frame's result for the player.
final class FrameSnapshot {
  FrameSnapshot({
    required this.time,
    required this.frame,
    required this.clock,
    this.dt = 0,
    this.moved,
    required this.stateOrder,
    required this.world,
    this.skeletons = const [],
    this.scenes,
    this.liveAgents,
    this.runtimeEntries = const [],
    this.propertyAgents = const [],
    this.visibilityChanged = const [],
    this.preloadRequests = const [],
    this.upcoming = const [],
    this.scheduled = const [],
    this.sceneEndsIn = -1,
    this.cameraCurrent,
    this.rendered = true,
    this.sliceEnded,
    this.focused = false,
    this.godMode = false,
    this.renderQuality = 0,
    this.renderQualityPref = 7,
    this.antiAliasing = FinalAntiAliasing.smaa,
    this.textureVersion = 0,
    this.textures,
    this.cursorSets = const [],
    this.savePreviews = const [],
    this.logTail,
    this.phases = const [],
    this.timings = const [],
    this.extensions,
    this.storeFrame = 0,
    this.store,
    this.events = const FrameEventsAt(0, 0, 0),
    this.propsFrame = 0,
    this.propsStore = 0,
    this.propsTables,
    this.propsCheck,
  });

  /// The place of this frame's events in the sim's event ring. An event
  /// field that the ring holds is empty here until an [EventRingReader]
  /// fills it.
  final FrameEventsAt events;

  /// The property store's table changes for its readers, null when none.
  final PropTables? propsTables;

  /// With MCSM_PROPS_READ_CHECK, the hashes of the named sets as the game
  /// held them at the publish ([propsReadHashes]), null on other frames.
  final Map<String, Int64List>? propsCheck;

  /// The frame of the property store's own store that holds this frame's
  /// sets, 0 when none was open, and the count of those stores made, the
  /// last of which published it.
  final int propsFrame;
  final int propsStore;

  /// The frame of the sim store's slot that holds this frame, 0 when the
  /// sim wrote none.
  final int storeFrame;

  /// The sim store's table changes, null when none.
  final StoreTables? store;

  /// The extensions' parts of the frame by id, or null when none changed
  /// (GameExtensionState.takeFrame).
  final Map<String, Uint8List>? extensions;

  /// Runtime time, the frame number and the game clock (Σ dt).
  final double time;
  final int frame;
  final double clock;

  /// The tick's own step (0: no tick, the first snapshot): what the player's
  /// particle emitters step on, paused or not.
  final double dt;

  /// The agents with chore states: every name in order when the order
  /// changed (null: as last frame), and the agents a chore's mover started
  /// or stopped moving (true: moved; null: none). Poses go with [world],
  /// properties with [propsTables]. Both are null with the sim's frame store,
  /// whose `Placement.moved` holds the moved flags.
  final List<String>? stateOrder;
  final Map<String, bool>? moved;

  /// Placement changes (attachments, poses, anchors). With the sim's frame
  /// store it holds only the attachments and the poses that are not over a
  /// skeleton.
  final WorldDelta world;

  /// Skeletons the packed poses ([PackedPose]) name for the first time: id
  /// and joint names. Empty with the sim's frame store, whose tables carry
  /// the skeletons of its poses.
  final List<(int, List<String>)> skeletons;

  /// The active scenes in order, when they changed (null: as last frame).
  final List<SceneFrame>? scenes;

  /// Every live agent in [SceneManager.liveAgents] order, when that changed
  /// (null: as before).
  final List<LiveAgent>? liveAgents;

  /// Agents the game created at run time since the last frame (in order):
  /// name, manifest-shaped json (`SliceIndex.addRuntimeAgent`) and the
  /// agent key that the sim gave it.
  final List<(String, Map<String, Object?>, int)> runtimeEntries;

  /// The runtime's property agents added since the last frame (in order).
  final List<String> propertyAgents;

  /// Agents whose visibility the game changed; scenes `ScenePreload` asked
  /// for.
  List<String> visibilityChanged, preloadRequests;

  /// Scenes the game is about to open (GameSession.upcoming): the player
  /// loads them ahead. Not game state.
  List<String> upcoming;

  /// Scenes whose need time the game's `ScenePreload` set or brought
  /// earlier since the last frame (PreloadScheduler.sceneNeeds), with that
  /// game time. Not game state.
  List<({String scene, double at})> scheduled;

  /// Seconds of game time until the cut chore that ends the shown scene
  /// ends, or -1. Not game state.
  final double sceneEndsIn;

  /// The session's camera, null with the sim's frame store, which holds it.
  final CameraView? cameraCurrent;
  final bool rendered;
  final String? sliceEnded;

  /// The input gate and god mode, echoed.
  final bool focused, godMode;

  /// The exe's render quality level ([GameSession.renderQuality]) and the
  /// prefs' Render Quality (1–9).
  final int renderQuality, renderQualityPref;

  /// The frame's final anti-aliasing ([GameSession.finalAntiAliasing]).
  final FinalAntiAliasing antiAliasing;

  /// The texture-override version and, when it changed, every agent's
  /// overrides by entry index.
  final int textureVersion;
  final Map<int, TextureOverrides>? textures;

  /// Lua's cursor moves this frame (the player warps the pointer).
  List<(double, double)> cursorSets;

  /// The preview files of the bundles the game saved this frame into a
  /// store on disk (`UserStore.previewPath`). The player writes the
  /// frame's picture into them.
  List<String> savePreviews;

  /// The event log's lines since the last frame (null: the player shares
  /// the sim's log, one isolate).
  List<Map<String, Object?>>? logTail;

  /// The frame's game phases and sim sections in ms (`onPhase`, the
  /// bridge, loads), for the profiler.
  final List<(String, double)> phases, timings;
}

/// What the player draws this frame ([DrawRequest]): asked for after the
/// scene hosts are synced and the audio bridge ran, as the player read it in
/// one isolate.
final class DrawRequest {
  const DrawRequest(
    this.shown,
    this.hosts, {
    this.texts = true,
    this.predictShown = false,
    this.overlay = true,
  });

  /// The shown 3D host's scene file (null: none).
  final String? shown;

  /// The other scenes with a host (lower-cased files): the UI scenes and
  /// the 3D scenes besides [shown] (drawn over it in the exe's order).
  final Set<String> hosts;

  /// The shown scene is the one the player will show after this frame's
  /// host sync — [firstDrawn3dScene] — not [shown] (a frame asked for
  /// ahead, before that sync).
  final bool predictShown;

  /// Whether the player reads the overlay model (texts, marks, prompts, the
  /// timer and fade: drawn by the player only without the UI scenes' own
  /// assets). Without it the model is not made (perf: its reads, strings
  /// and objects each draw, copied across isolates).
  final bool overlay;

  /// Resolve and send the hosts' world texts (across isolates). One isolate
  /// resolves each as the player lays it out ([GameView.liveText]).
  final bool texts;
}

/// The game's answers for drawing a frame.
final class DrawFrame {
  const DrawFrame({
    this.shownCamera,
    this.shownHidden = false,
    this.cameras = const {},
    this.texts = const {},
    this.textLines = const {},
    this.cursor = (x: 0, y: 0),
    this.cursorHidden = false,
    this.cursorLook,
    this.screenQuads = const [],
    required this.overlay,
    this.timings = const [],
    this.aspect = 16 / 9,
    this.forceAspect = false,
    this.routeScreenWidth = 0,
    this.routeScreenHeight = 0,
    this.enlighten = const [],
    this.probeSH = const {},
    this.dusters = const [],
    this.dusterPoints = const {},
  });

  /// The shown scene's Enlighten maps with this frame's solve
  /// (EnlightenUpdate.maps): per system its name Symbol (16 hex digits),
  /// size, and its texels: at [EnlightenDraw.address] in the sim's
  /// PoseStore block (read in place; it comes back with the release of a
  /// later frame), or as [EnlightenDraw.bytes] without a store.
  final List<EnlightenDraw> enlighten;

  /// The shown scene's probe-lit agents' probe SH this frame by entry index
  /// (EnlightenUpdate.probeSH).
  final Map<int, Float32List> probeSH;

  /// The shown scene's duster passes due this frame (scene, light, update;
  /// EnlightenUpdate.dusterRequests), and each scene's systems' input
  /// points, sent with its first request.
  final List<(String, String, int)> dusters;
  final Map<String, List<Float32List>> dusterPoints;

  /// The shown scene's camera view and hidden flag.
  final CameraView? shownCamera;
  final bool shownHidden;

  /// Each other drawn scene's camera view (null: no camera), by lower-cased
  /// file.
  final Map<String, CameraView?> cameras;

  /// World texts' strings that changed, by entry index.
  final Map<int, String> texts;

  /// The drawn scenes' texts linked to a subtitle line, by entry index:
  /// the line's playback fraction ([textLineProgress]), all of them each
  /// frame.
  final Map<int, double> textLines;

  final ({double x, double y}) cursor;
  final bool cursorHidden;
  final CursorLook? cursorLook;

  /// The screen overlays' quads (the save indicator, the loading screen).
  final List<ScreenQuad> screenQuads;
  final OverlayModel overlay;

  /// Sim sections timed since the snapshot (the audio bridge, loads).
  final List<(String, double)> timings;

  /// The screen's aspect and force flag ([GameSession.renderAspect],
  /// [GameSession.forceAspect]): the player places the 3D and UI scenes in
  /// the window with [exeScreen].
  final double aspect;
  final bool forceAspect;

  /// While a route replays, the screen of the window it recorded, in device
  /// pixels ([GameSession.display]'s render size; 0 when live): the player
  /// renders at that size, so a replay goes through the recorded run's
  /// render-size changes whatever its own window is.
  final int routeScreenWidth, routeScreenHeight;
}

/// One Enlighten map of a draw's answers ([DrawFrame.enlighten]).
typedef EnlightenDraw = ({
  String system,
  int width,
  int height,
  int address,
  Uint8List? bytes,
  int version,
});

/// The renderer's duster pass result for [light] of [scene] in system
/// [system], dispatched at the Enlighten update [at]
/// (EnlightenUpdate.deliverDust).
final class DusterOp extends InputOp {
  const DusterOp(this.scene, this.light, this.system, this.words, this.at);
  final String scene, light;
  final int system, at;
  final Uint8List words;
}

/// One player input, applied before the next game tick in order.
sealed class InputOp {
  const InputOp();
}

/// A key or button went down or up (`keysDown`).
final class KeyOp extends InputOp {
  const KeyOp(this.vk, this.down);
  final int vk;
  final bool down;
}

/// An event posted to the game; [pick]: its agent is the pick under (x, y)
/// as the game stands when it is applied.
final class PostOp extends InputOp {
  const PostOp(
    this.code,
    this.type, {
    this.x = 0,
    this.y = 0,
    this.pick = false,
  });
  final int code, type;
  final double x, y;
  final bool pick;

  InputEvent event(GameAgent? Function(double x, double y) pickAt) =>
      InputEvent(code, type, x: x, y: y, agent: pick ? pickAt(x, y) : null);
}

/// The host's game pad as the poll reads it (`pad`); sent when it changes.
final class PadOp extends InputOp {
  const PadOp(this.state);
  final PadState state;
}

/// The host's window in pixels (`setDevice`): the device and the prefs'
/// window sizes.
final class WindowOp extends InputOp {
  const WindowOp(this.width, this.height);
  final int width, height;
}

/// The host cursor (`hostCursor`).
final class HostCursorOp extends InputOp {
  const HostCursorOp(this.x, this.y);
  final double x, y;
}

/// The player applied the snapshot of [frame] and read its poses: the
/// pose blocks that snapshot (or an earlier one) replaced are the sim's
/// again ([PoseStore.release]).
final class ReleaseOp extends InputOp {
  const ReleaseOp(this.frame);
  final int frame;
}

/// The window's focus (the input gate).
final class FocusOp extends InputOp {
  const FocusOp(this.focused);
  final bool focused;
}

/// A read on the player's replica that made a property view (`view`) or an
/// agent's sets (`set`): the sim makes them too ([entry]: the entry the read
/// named, by index).
final class TouchOp extends InputOp {
  const TouchOp(this.kind, this.agent, this.entry);
  final String kind, agent;
  final int? entry;
}

/// A log line the player added (warnings, `host`, `held`).
final class LogOp extends InputOp {
  const LogOp(this.t, this.type, this.fields);
  final double t;
  final String type;
  final Map<String, Object?> fields;
}

/// Toggles from the player: god mode, the autopilot.
/// The player's Render Quality control: [value] (1–9) to the prefs, saved,
/// applied ([GameSession.changeRenderQuality]).
final class RenderQualityOp extends InputOp {
  const RenderQualityOp(this.value);
  final int value;
}

/// A graphics pref the player set (the F1 panel): [key] to [value] in the
/// game's prefs (null: the player's value removed, so the default holds),
/// saved ([GameSession.hostPref]).
final class PrefOp extends InputOp {
  const PrefOp(this.key, this.value);
  final String key;
  final num? value;
}

/// An event of the extension [id] from the host, such as an input of the
/// player's UI widgets ([GameSession.postExtension]).
final class ExtensionOp extends InputOp {
  const ExtensionOp(this.id, this.event);
  final String id;
  final Object event;
}

final class FlagOp extends InputOp {
  const FlagOp(this.name, this.value);
  final String name;
  final bool value;
}
