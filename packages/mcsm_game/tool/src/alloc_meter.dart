import 'dart:ffi';
import 'dart:typed_data';

/// Counts the bytes that a stretch of code allocates in a product AOT
/// build, where the VM reports the new space's use only as its capacity.
///
/// [begin] collects the new space twice: the second collection promotes
/// everything that survived the first, which leaves the new space empty.
/// [end] fills the new space with chunks of [chunk] bytes until the next
/// collection. The chunks that fit are the room that the stretch left, and
/// the stretch's bytes are the room of an empty stretch less that room. The
/// count is exact to one chunk. The new space must hold the stretch: run
/// with `--new_gen_semi_initial_size` equal to `--new_gen_semi_max_size`.
final class AllocMeter {
  AllocMeter({this.chunk = 256});

  /// The bytes of one fill chunk, the count's resolution.
  final int chunk;

  static final _lib = DynamicLibrary.process();
  static final _currentGroup = _lib
      .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
        'Dart_CurrentIsolateGroup',
        isLeaf: true,
      );
  static final _oldUsed = _lib
      .lookupFunction<
        Int64 Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('Dart_IsolateGroupHeapOldUsedMetric', isLeaf: true);

  final Pointer<Void> _group = _currentGroup();

  /// The last fill chunk. Its store keeps the compiler from dropping the
  /// fill's allocations.
  static Object? lastChunk;

  /// A new-space object that dies at the next collection.
  WeakReference<Object> _probe = WeakReference(Object());

  /// The old space's use at [begin], which grows with objects too large
  /// for the new space.
  final Int64List _old = Int64List(1);

  /// The room of an empty stretch, in chunks.
  int _empty = -1;

  /// Whether the last stretch held a collection of its own: its bytes are
  /// then more than the new space holds and the count is a lower bound.
  bool collected = false;

  /// The bytes in the old space that the last stretch added.
  int oldBytes = 0;

  /// Fills the new space until a collection and returns the chunks that
  /// fit before it.
  int _fill() {
    _probe = WeakReference(Object());
    var n = 0;
    while (_probe.target != null) {
      // alloc: the fill that makes the collection.
      lastChunk = Uint8List(chunk - 24);
      n++;
    }
    lastChunk = null;
    return n;
  }

  /// Starts a stretch with the new space empty.
  void begin() {
    if (_empty < 0) {
      _fill();
      _fill();
      _empty = 0;
      // The room of an empty stretch, from a few empty stretches.
      for (var i = 0; i < 3; i++) {
        _fill();
        _fill();
        _probe = WeakReference(Object());
        _old[0] = _oldUsed(_group);
        final room = _fill();
        if (room > _empty) _empty = room;
      }
    }
    _fill();
    _fill();
    _probe = WeakReference(Object());
    _old[0] = _oldUsed(_group);
  }

  /// Ends the stretch that [begin] started and returns its new-space bytes.
  int end() {
    final old = _oldUsed(_group) - _old[0];
    // The old space shrinks while the concurrent sweeper frees pages.
    oldBytes = old > 0 ? old : 0;
    collected = _probe.target == null;
    if (collected) {
      _fill();
      return _empty * chunk;
    }
    final room = _fill();
    final bytes = (_empty - room) * chunk;
    return bytes > 0 ? bytes : 0;
  }
}

/// The bytes that one isolate's part of each frame allocates, summed over
/// the measured frames. A frame with a part that held a collection of its
/// own is a burst: its bytes are only known to be over the new space, so it
/// counts in [bursts] and [maxFrame] and not in the sums or [frames].
final class PhaseTally {
  PhaseTally(this.name);

  final String name;
  int frames = 0;
  int newBytes = 0;
  int oldBytes = 0;
  int maxFrame = 0;

  /// Parts that held a collection of its own.
  int collected = 0;

  /// Frames with such a part.
  int bursts = 0;
  int _frame = 0, _frameNew = 0, _frameOld = 0;
  bool _burst = false;

  /// Each closed frame's bytes, for the median.
  final _frames = <int>[];

  /// Adds one part that [meter] measured.
  void add(AllocMeter meter, int bytes) {
    _frame += bytes + meter.oldBytes;
    _frameNew += bytes;
    _frameOld += meter.oldBytes;
    if (meter.collected) {
      collected++;
      _burst = true;
    }
  }

  /// Closes a frame that may hold several parts of this isolate.
  void frameDone() {
    if (_frame > maxFrame) maxFrame = _frame;
    if (_burst) {
      bursts++;
    } else {
      frames++;
      newBytes += _frameNew;
      oldBytes += _frameOld;
      _frames.add(_frame);
    }
    _frame = _frameNew = _frameOld = 0;
    _burst = false;
  }

  /// The bytes of the median frame that counts, which leaves out one-off
  /// loads.
  int get median {
    if (_frames.isEmpty) return 0;
    final sorted = [..._frames]..sort();
    return sorted[sorted.length ~/ 2];
  }

  Map<String, Object> toJson() => {
    'frames': frames,
    'new': newBytes,
    'old': oldBytes,
    'max': maxFrame,
    'median': median,
    'collected': collected,
    'bursts': bursts,
  };
}
