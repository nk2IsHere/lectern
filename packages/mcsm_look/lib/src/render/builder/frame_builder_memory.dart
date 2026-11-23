part of 'frame_builder.dart';

/// What S2's frame keeps from one frame to the next: the last view matrix
/// (motion vectors, the previous view-projection), the scene's own clock
/// and each agent's last world matrix (BufferObject's previous world).
class FrameMemory {
  FrameMemory({Map<String, Map<String, AgentMemoEntry>>? agentMemo})
    : agentMemo = agentMemo ?? {};
  List<double>? prevView;

  /// The full-screen draws of this memory's frames (FrameContext.screen).
  final screens = ScreenDrawKeep();

  /// The drawn view's frame scratch and published objects (FrameSlots).
  final slots = FrameSlots();

  /// The scene clock (sMaterialSceneTime): the exe adds each frame's step
  /// and wraps at six hours (formats/s2/frame.md "BufferScene").
  double sceneTime = 0;
  int frame = 0;

  /// Each agent's world as it last drew (BufferObject's last world), with
  /// the property set it drew from: an agent of the same name in another
  /// scene is another render object, with a last world of its own.
  final _lastWorld = <String, (Object?, Float32List)>{};

  /// [a]'s world as it last drew, or null when it has not drawn.
  Float32List? lastWorld(SceneAgent a) => switch (_lastWorld[a.name]) {
    (final set, final world) when identical(set, a.keysSet) => world,
    _ => null,
  };

  /// Keeps [a]'s world as its last, reusing the kept matrix.
  void keepWorld(SceneAgent a) {
    final had = _lastWorld[a.name];
    if (had != null && identical(had.$1, a.keysSet)) {
      had.$2.setAll(0, a.world);
    } else {
      _lastWorld[a.name] = (a.keysSet, Float32List.fromList(a.world));
    }
  }

  /// Values read from an agent's keys, kept from frame to frame while its
  /// keys' version holds (agentMemo), by slot and agent; a warm-up's own
  /// memory may share the frames' (FrameBuilder.warmScene's [memos]).
  final Map<String, Map<String, AgentMemoEntry>> agentMemo;

  /// Each light agent's EnvLight, kept while its keys' version, world
  /// frame and visibility hold.
  final lights = <String, _LightMemo>{};

  /// The scenes' particle emitters and buckets (made with the first frame
  /// that steps them).
  FrameParticles? particles;

  /// What a pass group keeps from frame to frame by its own slot name (the
  /// cascades' cull dispatches, the skinning's), one lookup a frame.
  final passMemo = <String, Object>{};

  /// The light environment block's scratch (mesh_draws.dart).
  Uint32List? envDataScratch;

  /// Each view's BufferScene ring (BuildFrame.scene).
  final sceneRings = HashMap<FrameSource, BlockRing>.identity();

  /// Each source's BufferCamera in a ring, its version, and the view
  /// matrices: this frame's and the last ([prevView]), two kept lists in
  /// turn (perf: a block, a view list and a record a frame).
  final cameraRings = HashMap<FrameSource, BlockRing>.identity();
  final cameraGiven = HashMap<FrameSource, Uint8List>.identity();
  final cameraVersions = HashMap<FrameSource, int>.identity();
  final viewMatrices = [Float64List(16), Float64List(16)];
  int viewTurn = 0;

  /// Each agent's BufferObject state, refilled in place (mesh_draws.dart
  /// drawObjectBlock).
  final objectStates = <String, AgentObjectState>{};
}

/// An agent's BufferObject as last made, with what it was made from (its
/// object inputs, world and last world): its bytes in a ring of three
/// blocks, [version] moved with each change, which keeps compare instead
/// of the bytes' identity (a ring's block comes back; perf: a block, two
/// matrix copies and a record per moved agent a frame).
final class AgentObjectState {
  Object? inputs;
  final world = Float32List(16), prev = Float32List(16);
  bool hasPrev = false;
  Uint8List? bytes;
  int version = 0;
  final ring = BlockRing();
}

typedef _LightMemo = (int, Object?, List<double>, List<double>, bool, EnvLight);
