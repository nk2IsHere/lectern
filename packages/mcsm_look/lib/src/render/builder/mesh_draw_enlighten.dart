part of 'mesh_draws.dart';

/// The Enlighten map [d] samples this frame: its agent's system's
/// ([_AgentKeys.enlighten]) when the agent is not probe-lit, the frame has
/// the system (render feature 11 on) and the mesh has the UV set the
/// ENL_TEXTURE vertex stages read (TEXCOORD4); null otherwise. The exe's
/// draw binds the system's texture as Sampler_sEnlightenMap only so, and
/// the program follows what is bound (formats/s2/enlighten.md "Mesh
/// draws").
TargetTexture? _enlighten(BuildFrame f, MeshDraw d) {
  final (system, probeLit) = d._agent.enlighten;
  if (system == null || probeLit || !d.hasEnlightenUv) return null;
  return enlightenMap(f, system);
}

/// [d]'s agent's probe SH this frame (EnlightenSource.probeSH): a
/// probe-lit agent's with a light group, as its source gives it; null
/// otherwise.
Float32List? _probeSH(BuildFrame f, MeshDraw d) {
  if (!d._agent.enlighten.$2 || d.group == null) return null;
  final s = f.source;
  return s is EnlightenSource
      ? (s as EnlightenSource).probeSH(d.agent.name)
      : null;
}

/// BufferLightAmbient of probe-lit [d]: the exe gives such an object a
/// block of its own per light group, filled as the group's, adds the probe
/// file's SH at the object's point to each of its twelve floats in
/// float32, then the Enlighten probes' interpolated SH: a character takes
/// the baked light of the scene's static lights and the bounce of the
/// lights Enlighten sees on top of its group's ambient. Made once a frame
/// per agent, into its ring of three (formats/s2/enlighten.md "Probe
/// consumers").
Uint8List _probeAmbient(BuildFrame f, MeshDraw d, Float32List sh) =>
    _cachesOf(f).probeAmbient[d.agent.name] ??= _newProbeAmbient(f, d, sh);

Uint8List _newProbeAmbient(BuildFrame f, MeshDraw d, Float32List sh) {
  final base = drawLightBlocks(
    f,
    d.group!,
    d.lightmap != null ? 1 : 2,
  )['BufferLightAmbient']!;
  final ring = _probeRings[d.agent.name] ?? _newRing(d.agent.name);
  final (bytes, floats) = ring.next(base.length);
  bytes.setAll(0, base);
  final m = f.index.members[19]!;
  for (var c = 0; c < 3; c++) {
    final at = m[_ambientNames[c]]!.offset;
    for (var k = 0; k < 4; k++) {
      final i = c * 4 + k;
      floats[at + k] = ucrt.r32(ucrt.r32(floats[at + k] + sh[i]) + sh[12 + i]);
    }
  }
  return bytes;
}

const _ambientNames = [
  'sLightAmbientSHR',
  'sLightAmbientSHG',
  'sLightAmbientSHB',
];

/// A probe-lit agent's BufferLightAmbient blocks, three in turn, so a plan
/// still read after the next frame's build keeps its own frame's.
final class _ProbeRing {
  final _blocks = List<(Uint8List, Float32List)?>.filled(3, null);
  int _turn = 0;

  (Uint8List, Float32List) next(int length) {
    _turn = (_turn + 1) % 3;
    final had = _blocks[_turn];
    if (had != null && had.$1.length == length) return had;
    return _block(length);
  }

  // alloc-cold: a probe-lit agent's block, three per agent
  (Uint8List, Float32List) _block(int length) {
    final b = Uint8List(length);
    return _blocks[_turn] = (b, b.buffer.asFloat32List());
  }
}

final _probeRings = <String, _ProbeRing>{};

// alloc-cold: once per probe-lit agent
_ProbeRing _newRing(String agent) => _probeRings[agent] = _ProbeRing();

/// [_probeAmbient] by role (`BufferLightAmbient <agent>`), for the kept
/// draws: their block changes each frame the probes' light does.
Uint8List _probeRoleOf(BuildFrame f, MeshDraw d, Float32List sh) =>
    _cachesOf(f).probeRoles[d.agent.name] ??= f.context.role(
      _probeRoles[d.agent.name] ?? _newProbeRole(d.agent.name),
      _probeAmbient(f, d, sh),
    );

final _probeRoles = <String, FrameRole>{};

// alloc-cold: once per probe-lit agent
FrameRole _newProbeRole(String agent) =>
    _probeRoles[agent] = FrameRole('BufferLightAmbient $agent');
