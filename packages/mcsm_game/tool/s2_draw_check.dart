/// Checks S2's per-draw constant buffers and program choice against an
/// oracle frame dump (research/2026-11-03/s2r/oracle/rdc_state.py): plays
/// the debug start headless to the dump's chore time, then for each mesh
/// draw of the given passes builds BufferObject, BufferInstance,
/// BufferMaterialBase and BufferMaterialMain (mcsm_look draw_buffers.dart,
/// material_s2.dart) and the program (program_choice.dart), and compares
/// them with the exe's, member by member and bit for bit.
///
/// ```
/// dart run tool/s2_draw_check.dart <slice> <dump dir> [--passes=65,15,46]
///     [--eid=2307] [--script=OrderHallTreasureRoom201] [--chore=cs_Enter_1]
///     [--time=3.5333] [-v]
/// ```
/// `<dump dir>` holds `st/` (frame.jsonl, blob/) and `meshes.json`.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

/// Material pass type each oracle pass draws (formats/s2/frame.md).
const _passTypes = {65: 0, 15: 5, 46: 2, 3: 2, 4: 2, 9: 2, 10: 2};

/// Dynamic bits each oracle pass adds: the cascade shadow pass draws with
/// MESH_SHADOW_CASCADE, the light shadow passes 4 and 9 with
/// VAR_CAMERA_CLIP_PLANES.
const _passBits = {46: s2MeshShadowCascade, 4: 1 << 13, 9: 1 << 13};

Future<void> main(List<String> args) async {
  final pos = [
    for (final a in args)
      if (!a.startsWith('-')) a,
  ];
  if (pos.length < 2) {
    stdout.writeln('usage: s2_draw_check.dart <slice> <dump dir> [options]');
    return;
  }
  final verbose = args.contains('-v');
  final passes = (_opt(args, 'passes') ?? '65,15,46')
      .split(',')
      .map(int.parse)
      .toSet();
  final onlyEid = int.tryParse(_opt(args, 'eid') ?? '');
  final dump = pos[1];
  final records = [
    for (final l in File('$dump/st/frame.jsonl').readAsLinesSync())
      jsonDecode(l) as Map<String, Object?>,
  ];
  final meshOf =
      (jsonDecode(File('$dump/meshes.json').readAsStringSync()) as Map)
          .cast<String, List>();

  late final GameSession g;
  g = GameSession(
    pos.first,
    log: (_) {},
    time: () => fixedTimeSeed + g.clock.floor(),
  );
  g.bootDebugEntry(
    g.bootEpisodeSet,
    _opt(args, 'script') ?? 'OrderHallTreasureRoom201',
    null,
  );
  g.controls.focused = true;
  final chore = _opt(args, 'chore') ?? 'cs_Enter_1';
  final want = double.parse(_opt(args, 'time') ?? '3.5333');
  var reached = false;
  for (var i = 0; i < 20000 && g.runtime.time < 300 && !reached; i++) {
    g.tick();
    for (final c in g.runtime.engine.playing) {
      if (c.data.name.contains(chore) && c.controller.time >= want - 1e-4) {
        reached = true;
      }
    }
  }
  if (!reached) {
    stderr.writeln('$chore never reached $want s');
    exitCode = 1;
    return;
  }
  final rt = g.runtime;
  final sliceDir = _sliceDir(rt.slice.root);
  final index = S2ShaderIndex.load(sliceDir)!;
  final byChecksum = {
    for (final MapEntry(:key, :value) in index.shaders.entries)
      if (value.json['checksum'] case final String c) c: key,
  };
  final data = _SliceData(sliceDir);
  final lightmaps = _lightmaps(rt.slice.allAgents.map((a) => a.json));

  final stats = _Stats();
  for (final r in records) {
    final eid = int.parse('${r['eid']}');
    if (r['draw'] == null || !passes.contains(r['pass'])) continue;
    if (onlyEid != null && eid != onlyEid) continue;
    final vb = (meshOf['$eid'] ?? const ['?']).first as String;
    if (vb == '?') continue;
    final stem = vb.split('#').first;
    final mesh = data.streams(stem);
    if (mesh == null) continue;
    final draw = r['draw'] as Map;
    final shadow = (r['pass'] as int) != 65 && (r['pass'] as int) != 15;
    final batch =
        _batch(mesh, draw['indexOffset'] as int, shadow) ??
        _batch(mesh, draw['indexOffset'] as int, !shadow);
    if (batch == null) continue;
    final exe = _exeBlocks(r, index, byChecksum, dump);
    final material = data.material(stem, mesh, batch.material);
    final agents = [
      for (final a in rt.slice.allAgents)
        if (((a.json['meshes'] as List?) ?? const []).any(
          (m) => m is Map && m['mesh'] == '$stem.d3dmesh',
        ))
          a.name,
    ];
    if (agents.isEmpty || material == null) continue;
    // Several agents may share a mesh: take the one whose world row 0 lies
    // closest to the exe's.
    final exeObj = exe['BufferObject'];
    String agent = agents.first;
    if (exeObj != null && agents.length > 1) {
      final ef = Float32List.sublistView(exeObj);
      var best = double.infinity;
      for (final a in agents) {
        final w = rt.world.worldOf(a).storage;
        var d = 0.0;
        for (var k = 0; k < 16; k++) {
          d += (w[k] - ef[(k % 4) * 4 + k ~/ 4]).abs();
        }
        if (d < best) (best, agent) = (d, a);
      }
    }
    final view = rt.properties(agent);
    Object? agentKey(String k) => view[k];
    final world = Float32List.fromList(rt.world.worldOf(agent).storage);
    final lm = lightmaps['$stem.d3dmesh'];
    final label = '$eid p${r['pass']} $agent b${batch.material}';
    final ours = <String, Uint8List>{
      'BufferObject': s2BufferObject(
        index.members[3]!,
        world,
        S2ObjectInputs.fromKeys(agentKey),
      ),
      'BufferInstance': s2BufferInstance(index.members[4]!, mesh, lightmap: lm),
    };
    final kin = [
      for (final b in mesh.batches)
        if (b.shadow == batch.shadow) b,
    ];
    ours['BufferMeshBatch'] = s2BufferMeshBatch(
      index.members[22]!,
      kin.indexOf(batch),
      batch,
    );
    final (mat, chain) = material;
    final mb = s2MaterialBuffers(
      mat,
      materialKeys: chain,
      agentKeys: agentKey,
      draw: S2MaterialDrawInputs(
        time: s2Float(agentKey, 'Render Material Time', 0),
      ),
    );
    ours['BufferMaterialBase'] = mb.baseBytes;
    ours['BufferMaterialMain'] = mb.mainBytes;
    for (final MapEntry(key: name, value: theirs) in exe.entries) {
      final mine = ours[name];
      if (mine == null) continue;
      final members = switch (name) {
        'BufferObject' => index.members[3]!,
        'BufferInstance' => index.members[4]!,
        'BufferMeshBatch' => index.members[22]!,
        _ => null,
      };
      stats.compare(label, name, mine, theirs, members, verbose);
    }
    _checkProgram(
      stats,
      label,
      r,
      index,
      byChecksum,
      mat.slots[0]!,
      chain,
      mesh,
      batch,
      lm != null,
      verbose,
    );
  }
  stats.report();
}

/// The slice directory under [root] that holds `shaders/programs.json`.
String _sliceDir(String root) {
  if (File('$root/shaders/programs.json').existsSync()) return root;
  for (final d in Directory('$root/slices').listSync()) {
    if (File('${d.path}/shaders/programs.json').existsSync()) return d.path;
  }
  throw StateError('no S2 shaders under $root');
}

S2MeshBatch? _batch(S2MeshStreams mesh, int start, bool shadow) {
  for (final b in mesh.batches) {
    if (b.startIndex == start && b.shadow == shadow) return b;
  }
  return null;
}

/// The exe's constant buffers of one draw by block name: each stage's
/// shader names its `cb#` slots' blocks.
Map<String, Uint8List> _exeBlocks(
  Map<String, Object?> r,
  S2ShaderIndex index,
  Map<String, String> byChecksum,
  String dump,
) {
  final out = <String, Uint8List>{};
  for (final s in (r['stages'] as Map).values.cast<Map>()) {
    final id = byChecksum[('${s['shader']}').split('.').last];
    final shader = id == null ? null : index.shaders[id];
    if (shader == null) continue;
    for (final b in shader.blocks) {
      final h = (s['cb'] as Map)['cb${b.slot}'];
      if (h == null || out.containsKey(b.name)) continue;
      out[b.name] = File('$dump/st/blob/$h.bin').readAsBytesSync();
    }
  }
  return out;
}

/// The scene lightmap entries of quality 0 by mesh file name.
Map<String, S2LightmapEntry> _lightmaps(Iterable<Map<String, Object?>> agents) {
  final out = <String, S2LightmapEntry>{};
  for (final a in agents) {
    final v = (a['keys'] as Map?)?['Render Scene Lightmap Data'];
    if (v is! Map) continue;
    for (final e in (v['mEntries'] as List).cast<Map>()) {
      if (e['mLightQuality'] != 0) continue;
      List<double> d(String k) => [
        for (final x in e[k] as List) (x as num).toDouble(),
      ];
      out[(e['mMeshName'] as Map)['name'] as String] = S2LightmapEntry(
        d('mTextureScale'),
        d('mTextureOffset'),
        e['mTexturePage'] as int,
      );
    }
  }
  return out;
}

void _checkProgram(
  _Stats stats,
  String label,
  Map<String, Object?> r,
  S2ShaderIndex index,
  Map<String, String> byChecksum,
  S2MaterialSlot slot,
  S2KeyValue chain,
  S2MeshStreams mesh,
  S2MeshBatch batch,
  bool lightmapped,
  bool verbose,
) {
  final passType = _passTypes[r['pass']];
  if (passType == null) return;
  final stages = (r['stages'] as Map).cast<String, Map>();
  String? id(String stage) =>
      byChecksum[('${stages[stage]?['shader']}').split('.').last];
  final vs = id('Vertex'), ps = id('Pixel');
  final blend = s2Enum(chain, _hex('Material - Blend Mode'), 0);
  final translucent = s2Translucent(blend);
  // The light environment's bits are this check's input: the exe's own
  // program for the draw names them; every other bit is chosen here.
  int? lightBits;
  for (final p in index.programs.values) {
    if (p.passes.any((x) => x.vertex == vs && x.pixel == ps)) {
      lightBits = p.key.dynamicBits & 0x3f8;
      break;
    }
  }
  final choice = s2ChooseProgram(
    index,
    slot,
    passType,
    staticRequest: s2StaticRequest(
      skinned: mesh.skinned,
      lightmapped: lightmapped,
    ),
    dynamicRequest: s2DynamicRequest(
      lightBits: lightBits ?? 0,
      passBits: _passBits[r['pass']] ?? 0,
      blendMode: blend,
      translucent: translucent,
    ),
    allowedDynamic: s2MaterialAllowedDynamic(
      slot,
      lightModel: s2Enum(chain, _hex('Material - Light Model'), 3),
      rimEnabled: s2Bool(chain, _hex('Material - Light Rim Enable'), false),
    ),
  );
  final pass = choice?.program?.passes.first;
  final ok =
      pass != null && pass.vertex == vs && (ps == null || pass.pixel == ps);
  stats.program(label, ok, choice?.exact ?? false);
  if (!ok || verbose) {
    stdout.writeln(
      '$label program ${ok ? 'ok' : 'DIFF'}: exe $vs/$ps, ours '
      '${pass?.vertex}/${pass?.pixel} ${choice?.key} exact=${choice?.exact} '
      'blend=$blend',
    );
  }
  final effect = s2PassEffect(passType)!;
  final state = s2MeshDrawState(
    effect,
    blendMode: blend,
    translucent: translucent,
    doubleSided:
        s2Bool(chain, _hex('Material - Double Sided'), false) ||
        (batch.json['usage'] as int) & 4 != 0,
    glows: slot.glows,
  );
  final diffs = _stateDiffs(state, r, effect);
  stats.state(diffs.isEmpty);
  if (diffs.isNotEmpty || verbose) {
    stdout.writeln('$label state ${diffs.isEmpty ? 'ok' : diffs.join(', ')}');
  }
}

/// Where [s] differs from the draw's recorded Vulkan state (DXVK's: front
/// faces counter-clockwise under its flipped viewport, as D3D's clockwise).
List<String> _stateDiffs(S2DrawState s, Map<String, Object?> r, int effect) {
  final out = <String>[];
  final raster = r['raster'] as Map, depth = r['depth'] as Map;
  final cull = (raster['cull'] as String).toLowerCase();
  if ((cull == 'nocull' ? 'none' : cull) != s.cull) out.add('cull $cull');
  if (depth['write'] != s.depthWrite) out.add('depthWrite ${depth['write']}');
  if ((depth['func'] as String).toLowerCase() != s.depthFunc.toLowerCase()) {
    out.add('depthFunc ${depth['func']}');
  }
  final blends = (r['blends'] as List? ?? const []).cast<Map>();
  for (var i = 0; i < blends.length && i < s.blends.length; i++) {
    final b = blends[i], o = s.blends[i];
    if (b['on'] != o.enabled || b['mask'] != o.writeMask) {
      out.add('target$i on=${b['on']} mask=${b['mask']}');
    } else if (o.enabled &&
        '${(b['c'] as List).map((e) => '$e'.toLowerCase())}' !=
            '${o.color.map((e) => e.toLowerCase())}') {
      out.add('target$i ${b['c']}');
    }
  }
  return out;
}

String _hex(String name) => s2SymbolConcat('0' * 16, name);

/// The slice's mesh streams and materials, with each material's property
/// chain (its own keys, then its parent props in order, depth first).
class _SliceData {
  _SliceData(this.dir);
  final String dir;
  final _streams = <String, S2MeshStreams?>{};
  final _props = <String, Map<String, Object?>?>{};

  S2MeshStreams? streams(String stem) => _streams.putIfAbsent(stem, () {
    final f = File('$dir/meshes/$stem.s2vtx');
    return f.existsSync() ? S2MeshStreams.parse(f.readAsBytesSync()) : null;
  });

  /// Embedded material props (own keys, parents) by mMaterialName, from
  /// the mesh GLBs and the rig GLBs (skinned meshes' materials live there).
  late final Map<String, Map> _embedded = () {
    final out = <String, Map>{};
    for (final sub in ['meshes', 'rigs']) {
      final d = Directory('$dir/$sub');
      if (!d.existsSync()) continue;
      for (final f in d.listSync().whereType<File>()) {
        if (!f.path.endsWith('.glb')) continue;
        final glb = f.readAsBytesSync();
        final n = ByteData.sublistView(glb).getUint32(12, Endian.little);
        final gltf = jsonDecode(utf8.decode(glb.sublist(20, 20 + n))) as Map;
        for (final m in (gltf['materials'] as List? ?? const []).cast<Map>()) {
          final mat = (m['extras'] as Map?)?['material'] as Map?;
          final v = (mat?['properties'] as Map?)?['__T3MaterialData__'];
          if (v is! Map) continue;
          final name = ((v['value'] as Map)['mMaterialName'] as Map)[r'$sym'];
          out.putIfAbsent(s2Hex64(name as String), () => mat!);
        }
      }
    }
    return out;
  }();

  /// Batch material [index] of [mesh]: its compiled data from the mirror
  /// (by the mesh's material handle) and its property chain.
  (S2Material, S2KeyValue)? material(
    String stem,
    S2MeshStreams mesh,
    int index,
  ) {
    final handle = s2Hex64(mesh.materialHandles[index]);
    final mirror =
        jsonDecode(File('$dir/materials/$stem.d3dmesh.json').readAsStringSync())
            as Map;
    for (final e in (mirror['materials'] as List).cast<Map>()) {
      if (s2Hex64(e['resource'] as String) != handle) continue;
      final md = (e['material'] as Map)['material'] as Map<String, Object?>;
      final name = s2Hex64((md['mMaterialName'] as Map)[r'$sym'] as String);
      final m = _embedded[name] ?? const {};
      final props = ((m['properties'] as Map?) ?? const {})
          .cast<String, Object?>();
      final own = <String, Object?>{
        for (final MapEntry(:key, :value) in props.entries)
          _key(key): (value as Map)['value'],
      };
      final parents = [
        for (final p in (m['parents'] as List? ?? const [])) '$p',
      ];
      Object? chain(String key) {
        final k = _key(key);
        if (own.containsKey(k)) return own[k];
        for (final p in parents) {
          final v = _propValue(p, k);
          if (v != null) return v;
        }
        return null;
      }

      return (S2Material.fromJson(md), chain);
    }
    return null;
  }

  static final _hexKey = RegExp(r'^[0-9a-f]{16}$');
  static String _key(String k) => _hexKey.hasMatch(k) ? k : _hex(k);

  Object? _propValue(String file, String key) {
    final p = _props.putIfAbsent(file, () {
      final f = File('$dir/json/prop/$file.json');
      if (!f.existsSync()) return null;
      return (jsonDecode(f.readAsStringSync()) as Map)['root']
          as Map<String, Object?>;
    });
    if (p == null) return null;
    for (final e in (p['props'] as List).cast<Map>()) {
      if (s2Hex64((e['key'] as Map)[r'$sym'] as String) == key) {
        return e['value'];
      }
    }
    for (final par in (p['parents'] as List? ?? const []).cast<Map>()) {
      final v = _propValue(par['file'] as String, key);
      if (v != null) return v;
    }
    return null;
  }
}

/// Per-block, per-member and per-draw tallies.
class _Stats {
  final draws = <String, List<String>>{};
  final memberDiffs = <String, int>{};
  final memberSeen = <String, int>{};
  var programOk = 0, programDiff = 0, programExact = 0;

  void compare(
    String label,
    String block,
    Uint8List mine,
    Uint8List theirs,
    Map<String, S2Member>? members,
    bool verbose,
  ) {
    final a = Uint32List.sublistView(mine);
    final b = Uint32List.sublistView(
      theirs,
      0,
      (theirs.length ~/ 4).clamp(0, a.length) * 4,
    );
    final n = b.length < a.length ? b.length : a.length;
    final names = <int, String>{};
    if (members != null) {
      for (final MapEntry(:key, :value) in members.entries) {
        final span = value.count > 0
            ? value.count * (value.type == 7 ? 16 : 4)
            : s2MemberWidth(value.type);
        for (var k = 0; k < span; k++) {
          names[value.offset + k] = key;
        }
      }
    }
    final bad = <String>{};
    final seen = <String>{};
    for (var i = 0; i < n; i++) {
      final m = names[i] ?? '$block[$i]';
      seen.add(m);
      if (a[i] != b[i]) {
        bad.add(m);
        if (verbose) {
          final fa = Float32List.sublistView(mine)[i];
          final fb = Float32List.sublistView(theirs)[i];
          stdout.writeln('$label $block[$i] $m ours $fa exe $fb');
        }
      }
    }
    for (final m in seen) {
      memberSeen['$block.$m'] = (memberSeen['$block.$m'] ?? 0) + 1;
    }
    for (final m in bad) {
      memberDiffs['$block.$m'] = (memberDiffs['$block.$m'] ?? 0) + 1;
    }
    (draws[label] ??= []).add(
      bad.isEmpty ? '$block ok' : '$block ${bad.join(',')}',
    );
  }

  var stateOk = 0, stateDiff = 0;
  void state(bool ok) => ok ? stateOk++ : stateDiff++;

  void program(String label, bool ok, bool exact) {
    ok ? programOk++ : programDiff++;
    if (exact) programExact++;
  }

  void report() {
    stdout.writeln('== draws');
    for (final MapEntry(:key, :value) in draws.entries) {
      stdout.writeln('$key: ${value.join('; ')}');
    }
    stdout.writeln('== members (draws differing / compared)');
    for (final k in memberSeen.keys.toList()..sort()) {
      final d = memberDiffs[k] ?? 0;
      stdout.writeln('$k ${d == 0 ? 'ok' : 'DIFF'} $d/${memberSeen[k]}');
    }
    stdout.writeln(
      '== programs: $programOk match the exe\'s shaders, $programDiff differ '
      '($programExact exact keys)',
    );
    stdout.writeln('== draw states: $stateOk match, $stateDiff differ');
  }
}
