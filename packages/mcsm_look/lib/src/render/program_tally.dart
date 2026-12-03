// The programs that a run draws, counted per program pair for the census
// of the one shader set design ("Use at run time").
import 'dart:convert';

import 'package:prismarine_frame/prismarine_frame.dart';

import 'overlay_source.dart';
import 'shader_index.dart';

/// The render passes of S2 that the runner draws in pulled form.
const slicePulledPasses = {'gbuffer', 'cascadeShadows', 'main'};

/// The programs that the draws and dispatches of a run took. A pulled draw
/// counts under `cooked` with the cooked programs, every other draw and
/// dispatch under `own` with the plan's programs. A mesh draw of a pulled
/// pass without a pulled form also counts among the fallbacks with its
/// reason.
class ProgramTally {
  ProgramTally();

  /// The frames counted.
  int frames = 0;

  /// The draws of each program pair `<vertex>|<pixel>` per pass.
  final cooked = <String, Map<String, int>>{},
      own = <String, Map<String, int>>{};

  /// The draws of each fallback by reason, pass, programs and mesh.
  final fallbacks = <String, int>{};

  /// Counts a draw of [pass] with the programs [vertex] and [pixel].
  void draw(
    String pass,
    DrawPlan d,
    String vertex,
    String? pixel, {
    required bool pulled,
    String? refusal,
  }) {
    final pair = '$vertex|${pixel ?? ''}';
    final passes = (pulled ? cooked : own)[pair] ??= {};
    passes[pass] = (passes[pass] ?? 0) + 1;
    if (refusal == null) return;
    if (d.geometry case DrawMeshGeometry(:final mesh)) {
      final k = '$refusal\t$pass\t$pair\t$mesh';
      fallbacks[k] = (fallbacks[k] ?? 0) + 1;
    }
  }

  /// Counts a frame of [plan] and its dispatches. The draws count apart,
  /// as a runner records them ([draw]).
  void frame(FramePlan plan) {
    frames++;
    for (final p in plan.passes) {
      if (p case DispatchPlan(:final name, :final shader)) {
        final passes = own['$shader|'] ??= {};
        passes[name] = (passes[name] ?? 0) + 1;
      }
    }
  }

  /// Counts a frame of [plan], its draws in the pulled forms that [choice]
  /// gives them. Without [choice] every draw counts with its own programs.
  void plan(FramePlan plan, CookedChoice? choice) {
    frame(plan);
    for (final p in plan.passes) {
      if (p is! RenderPassPlan) continue;
      final draws = p.allDraws;
      // The runner does not draw a row of a cascade pass without a pulled
      // form.
      final rows = p.rows?.bounds == null ? 0 : p.rows!.plans.length;
      for (var i = 0; i < draws.length; i++) {
        final d = draws[i];
        final c = choice?.of(p.name, d);
        if (c?.reason != null && i < rows) continue;
        if (c == null) {
          draw(p.name, d, d.vertex, d.pixel, pulled: false);
        } else if (c.reason == null) {
          draw(p.name, d, c.vertex!, c.pixel, pulled: true);
        } else {
          draw(p.name, d, d.vertex, d.pixel, pulled: false, refusal: c.reason);
        }
      }
    }
  }

  /// The tally as JSON, the form [ProgramTally.fromJson] reads.
  Map<String, Object?> toJson() => {
    'frames': frames,
    'cooked': cooked,
    'own': own,
    'fallbacks': fallbacks,
  };

  /// Reads the form of [toJson].
  factory ProgramTally.fromJson(Map<String, Object?> j) {
    Map<String, Map<String, int>> pairs(Object? m) => {
      for (final MapEntry(:key, :value) in (m! as Map).entries)
        key as String: (value as Map).cast<String, int>(),
    };
    return ProgramTally()
      ..frames = j['frames']! as int
      ..cooked.addAll(pairs(j['cooked']))
      ..own.addAll(pairs(j['own']))
      ..fallbacks.addAll((j['fallbacks']! as Map).cast<String, int>());
  }
}

/// The pulled form that the runner gives a draw, made from the cooked
/// folder alone, for headless runs. [vertex] and [pixel] are the cooked
/// programs of a pulled draw. [reason] is the runner's reason for a draw
/// without a pulled form.
typedef PulledChoice = ({String? vertex, String? pixel, String? reason});

/// The runner's choice of pulled forms over the cooked folder [cooked] of
/// the overlay [slice], without a GPU. It follows prismarine's
/// `runner_pulled.dart` for S2's layout. A pass with no bucket at all is
/// taken as pulled.
class CookedChoice {
  CookedChoice(this.slice, this.cooked)
    : _index = ShaderIndex.loadFrom(cooked),
      _merged = _mergedPrograms(cooked),
      _sceneOf = _cookedScenes(cooked);

  final String slice;
  final FileSource cooked;
  final ShaderIndex? _index;
  final Map<String, (String, String)> _merged;
  final Map<String, List<String>> _sceneOf;
  final _scenes = <String, CookedScene>{};
  final _choices = Expando<PulledChoice>('pulled choice');
  final _sliceTextures = <String, bool>{};

  /// The overlay's choice, or null when it has no cooked folder.
  static CookedChoice? forSlice(String slice) =>
      switch (slicePulledSource(slice)) {
        final cooked? => CookedChoice(slice, cooked),
        null => null,
      };

  /// The choice for draw [d] of [pass], null in a pass that is not pulled.
  PulledChoice? of(String pass, DrawPlan d) {
    if (!slicePulledPasses.contains(pass)) return null;
    return _choices[d] ??= _choose(d);
  }

  bool _has(String id) =>
      id.startsWith('Frame/') || (_index?.shaders.containsKey(id) ?? false);

  PulledChoice _choose(DrawPlan d) {
    final g = d.geometry;
    final merged = _merged[d.pixel];
    final vertex = merged?.$1 ?? d.vertex;
    final pixel = d.pixel == null ? null : merged?.$2 ?? d.pixel;
    PulledChoice no(String why) => (vertex: null, pixel: null, reason: why);
    if (g is! DrawMeshGeometry) return no('not a mesh');
    if (g.streams.isNotEmpty &&
        g.streams.values.map((e) => e.$1.buffer).toSet().length != 1) {
      return no('skinned');
    }
    if (g.indirect != null) return no('indirect');
    if (!_has(vertex)) return no('no pulled vertex');
    if (pixel != null && !_has(pixel)) return no('no pulled pixel');
    final scene = _sceneFor(g.mesh);
    final list = scene?.meshes[g.mesh];
    final batch = list == null
        ? null
        : CookedBatch.at(
            list,
            g.firstIndex,
            g.indexCount,
            shadow: g.ibuffer == 1,
          );
    if (batch == null) return no('not cooked');
    if (merged == null && !_texturesCooked(d, scene!, pixel)) {
      return no('texture not cooked');
    }
    return (vertex: vertex, pixel: pixel, reason: null);
  }

  /// Whether every material input of the pulled [pixel] stage has an
  /// array, as the runner needs for a draw without a merged form.
  bool _texturesCooked(DrawPlan d, CookedScene scene, String? pixel) {
    final record = pixel == null ? null : _index?.shaders[pixel];
    for (final t in record?.textures ?? const <TextureSlot>[]) {
      if (!t.name.startsWith('Sampler_sMaterialInput')) continue;
      switch (d.pixelResources.textures[t.name]) {
        case ConstantTexture() || TargetTexture():
          continue;
        case FileTexture(:final stem)
            when scene.textureAt(stem) != null || _sliceTexture(stem):
          continue;
        default:
          return false;
      }
    }
    return true;
  }

  bool _sliceTexture(String stem) => _sliceTextures[stem] ??= OverlaySource(
    slice,
  ).exists('textures/$stem.ktx2');

  /// The first cooked scene that holds mesh [stem]. A mesh cooked into two
  /// scenes has the same batches in both.
  CookedScene? _sceneFor(String stem) {
    final name = _sceneOf[stem]?.first;
    if (name == null) return null;
    return _scenes[name] ??= CookedScene.fromJson(
      jsonDecode(utf8.decode(cooked.read('$name/cooked.json')))
          as Map<String, Object?>,
    );
  }

  static Map<String, List<String>> _cookedScenes(FileSource cooked) {
    final out = <String, List<String>>{};
    for (final name in cooked.folders('')) {
      final f = '$name/cooked.json';
      if (!cooked.exists(f)) continue;
      final j = jsonDecode(utf8.decode(cooked.read(f))) as Map;
      if (j['version'] != cookVersion) continue;
      for (final stem in (j['meshes']! as Map).keys) {
        (out[stem as String] ??= []).add(name);
      }
    }
    return out;
  }

  static Map<String, (String, String)> _mergedPrograms(FileSource cooked) {
    const f = 'shaders/merged.json';
    if (!cooked.exists(f)) return const {};
    return {
      for (final MapEntry(:key, :value)
          in (jsonDecode(utf8.decode(cooked.read(f))) as Map).entries)
        if (value case final Map v)
          'Mesh/$key.frag': (
            'MeshMerged/${v['program']}.vert',
            'MeshMerged/${v['program']}.frag',
          ),
    };
  }
}
