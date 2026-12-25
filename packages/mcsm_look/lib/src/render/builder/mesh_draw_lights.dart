part of 'mesh_draws.dart';

/// The light blocks of group [group], variant [variant]: BufferLightEnv,
/// BufferLightAmbient and BufferLightEnvData_High (formats/s2/lighting.md).
/// With [_openLamps] in [variant] the local lights have no shadows.
Map<String, Uint8List> drawLightBlocks(BuildFrame f, int group, int variant) =>
    _cachesOf(f).lights[group * 8 + variant] ??= _newLightBlocks(
      f,
      group,
      variant,
    );

// The miss path in a function of its own: an inline closure capturing
// locals gives the caller a context on every call, hits included (perf).
Map<String, Uint8List> _newLightBlocks(BuildFrame f, int group, int variant) {
  final m = f.index.members;
  // Built in scratch and kept per view (its source), group and variant:
  // last frame's blocks and map again while their bytes hold (perf: two
  // blocks and a map per group a frame, each view's).
  final kept = (_keptLights[f.source] ??= {})[group * 8 + variant] ??=
      _KeptLights();
  final slots = f.context.slots;
  final env = kept.env.give(
    slots,
    lightEnvBuffer(
      m[6]!,
      f.lights,
      group: group,
      variant: variant & ~_openLamps,
      cameraY: f.cameraState.position[1],
      keyShadow: f.keyShadow,
      scratch: true,
    ),
  );
  final ambient = kept.ambient.give(
    slots,
    lightAmbientBuffer(m[19]!, f.lights, group, scratch: true),
  );
  // Made once a frame (it reads no group or variant), and last
  // frame's block again while its bytes hold.
  final caches = _cachesOf(f);
  final shadowed = caches.envDataHigh ??= _envDataHigh(f);
  final high = variant & _openLamps == 0
      ? shadowed
      : caches.openDataHigh ??= _openDataHigh(f, shadowed);
  final had = kept.blocks;
  if (had != null &&
      identical(had['BufferLightEnv'], env) &&
      identical(had['BufferLightAmbient'], ambient) &&
      identical(had['BufferLightEnvData_High'], high)) {
    return had;
  }
  return kept.blocks = <String, Uint8List>{
    'BufferLightEnv': env,
    'BufferLightAmbient': ambient,
    'BufferLightEnvData_High': high,
  };
}

/// A view's light blocks for one group and variant as last made.
final class _KeptLights {
  final env = _KeptBlock(), ambient = _KeptBlock();
  Map<String, Uint8List>? blocks;
}

final _keptLights = Expando<Map<int, _KeptLights>>('kept light blocks');

/// [had] while [scratch] holds the same bytes, else a copy of [scratch].
Uint8List _keptCopy(Uint8List? had, Uint8List scratch) {
  if (had != null && had.length == scratch.length) {
    var same = true;
    for (var i = 0; i < had.length && same; i++) {
      same = had[i] == scratch[i];
    }
    if (same) return had;
  }
  return Uint8List.fromList(scratch);
}

/// The frame's BufferLightEnvData_High, built in the memory's scratch and
/// copied only when it differs from last frame's.
Uint8List _envDataHigh(BuildFrame f) {
  final mem = f.memory;
  final bytes = lightEnvDataHigh(
    f.index.members[15]!,
    f.lights,
    shadows: f.lightShadows,
    into: mem.envDataScratch,
    tint: f.builder.surfaceLight?.lampsTint,
  );
  // A scratch of the block's size was written into; else the block was
  // made anew and becomes the scratch.
  if (mem.envDataScratch?.length != bytes.length ~/ 4) {
    mem.envDataScratch = Uint32List.view(bytes.buffer);
  }
  // Kept per view (its source): the 3D view's and each UI view's differ,
  // and one slot for all copied every view each frame (perf).
  // alloc: once per view
  final kept = _keptEnvHigh[f.source] ??= _KeptBlock();
  return kept.give(f.context.slots, bytes);
}

/// The bit of a light variant for a character's draw by a library form in a
/// look with one shade per texel. That form reads a lamp's shadow with a soft
/// edge, thus its lamps have none.
const _openLamps = 4;

/// The light list [shadowed] without the shadows of its lights.
Uint8List _openDataHigh(BuildFrame f, Uint8List shadowed) {
  // alloc: once per view
  final kept = _keptOpenHigh[f.source] ??= _KeptOpen(shadowed.length);
  final words = kept.words;
  // alloc: a view of the block, in the frames that draw such a character
  words.setAll(0, Uint32List.sublistView(shadowed));
  final at = f.index.members[15]!['sLightEnvShadowViewportData']!.offset;
  for (final rec in f.lights.records) {
    words[at + rec.slot * 4 + 2] |= 0xff;
  }
  return kept.block.give(f.context.slots, kept.bytes);
}

/// A view's light list without shadows.
final class _KeptOpen {
  // alloc: once per view
  _KeptOpen(int bytes) : words = Uint32List(bytes ~/ 4);
  final Uint32List words;
  // alloc: once per view
  late final bytes = Uint8List.sublistView(words);
  // alloc: once per view
  final block = _KeptBlock();
}

final _keptOpenHigh = Expando<_KeptOpen>('kept open lamps');

final _keptEnvHigh = Expando<_KeptBlock>('kept env data high');

/// A block kept while its bytes hold. A change writes the next block of a
/// ring with the view's slots, else a new block. It is marked steady in a
/// frame after the one that wrote it and rewritten in the frame that wrote
/// it.
final class _KeptBlock {
  Uint8List? _bytes;
  int _made = -1;
  final _ring = BlockRing();

  /// [scratch]'s bytes as the kept block.
  Uint8List give(FrameSlots? slots, Uint8List scratch) {
    final had = _bytes;
    final bytes =
        (slots == null
            ? null
            : _ring.give(scratch, slots.frame, overwrite: false)) ??
        _keptCopy(had, scratch);
    final frame = slots?.frame ?? -1;
    if (!identical(bytes, had)) {
      _bytes = bytes;
      _made = frame;
    }
    if (_made == frame) {
      slots?.markRewritten(bytes);
    } else {
      slots?.markSteady(bytes);
    }
    return bytes;
  }
}
