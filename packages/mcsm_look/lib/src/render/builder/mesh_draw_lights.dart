part of 'mesh_draws.dart';

/// The light blocks of group [group], variant [variant]: BufferLightEnv,
/// BufferLightAmbient and BufferLightEnvData_High (formats/s2/lighting.md).
Map<String, Uint8List> drawLightBlocks(BuildFrame f, int group, int variant) =>
    (_cachesOf(f).lights[group] ??= {})[variant] ??= _newLightBlocks(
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
  final env = kept.env = _keptCopy(
    kept.env,
    lightEnvBuffer(
      m[6]!,
      f.lights,
      group: group,
      variant: variant,
      cameraY: f.cameraState.position[1],
      keyShadow: f.keyShadow,
      scratch: true,
    ),
  );
  final ambient = kept.ambient = _keptCopy(
    kept.ambient,
    lightAmbientBuffer(m[19]!, f.lights, group, scratch: true),
  );
  // Made once a frame (it reads no group or variant), and last
  // frame's block again while its bytes hold.
  final high = _cachesOf(f).envDataHigh ??= _envDataHigh(f);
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
  Uint8List? env, ambient;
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
  );
  // A scratch of the block's size was written into; else the block was
  // made anew and becomes the scratch.
  if (mem.envDataScratch?.length != bytes.length ~/ 4) {
    mem.envDataScratch = Uint32List.view(bytes.buffer);
  }
  // Kept per view (its source): the 3D view's and each UI view's differ,
  // and one slot for all copied every view each frame (perf).
  return _keptEnvHigh[f.source] = _keptCopy(_keptEnvHigh[f.source], bytes);
}

final _keptEnvHigh = Expando<Uint8List>('kept env data high');
