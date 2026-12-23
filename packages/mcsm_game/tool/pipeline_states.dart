/// Lists the pipeline states that the scenes of overlays draw with, without a
/// GPU. Each scene of an overlay is listed whole as the player's warm-up lists
/// it (EffectPasses.warmScene), or drawn from far away in S1, whose builder
/// lists nothing. It prints the count of the states of each scene with a look
/// and without it. `--records=<dir>,…` are folders with the `records.json` of
/// the app's programs, by default the ones that the player's build cooked.
/// `--out=<file>` writes the list that the player makes the look's states from
/// (PipelineStateList): the states of the app's programs that only the look
/// draws with, for each combination of the `--switches=<option>,…` being off.
/// `--every` counts both forms of each draw as the runner's warm-up makes them.
/// ```
/// dart run tool/pipeline_states.dart <overlay>... [--look=<id>]
///     [--records=<dir>,…] [--switches=<option>,…] [--only=<scene>]
///     [--out=<file>] [--every]
/// ```
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

import 'src/build_mods.dart';
import 'src/draw_states.dart';

Future<void> main(List<String> args) async {
  final overlays = args.where((a) => !a.startsWith('-'));
  if (overlays.isEmpty) {
    stdout.writeln('usage: pipeline_states.dart <overlay>... [--out=<file>]');
    exit(2);
  }
  final out = _List(_switchesOf(args));
  for (final name in overlays) {
    // An isolate has room for the scenes of one overlay.
    final listed = await Isolate.run(() => _statesOf(name, args));
    for (final (set, scene, states) in listed) {
      out.add(set, scene, states);
    }
  }
  if (_opt(args, 'out') case final file?) {
    final list = out.list;
    File(file).writeAsStringSync('${jsonEncode(list.toJson())}\n');
    stdout.writeln('$file: ${list.states.length} states');
  }
}

String? _opt(List<String> args, String name) => [
  for (final a in args)
    if (a.startsWith('--$name=')) a.substring(name.length + 3),
].firstOrNull;

List<String> _switchesOf(List<String> args) => [
  for (final s in (_opt(args, 'switches') ?? '').split(','))
    if (s.isNotEmpty) s,
];

/// The states of a scene that only the look draws with, by their JSON, with
/// the number of the set of options.
typedef _Listed = (int set, String scene, Map<String, PipelineState> states);

List<_Listed> _statesOf(String name, List<String> args) {
  registerBuildMods();
  final app = _recordsOf(_opt(args, 'records'));
  if (app.isEmpty) {
    throw StateError(
      'No records of the app programs. Give --records=<folder>.',
    );
  }
  final look = _opt(args, 'look') ?? 'vibrant';
  if (FrameLooks.slotOf({FrameLooks.key: look}, null) == null) {
    throw StateError(
      'No look $look. Point the game folder to its mod with $look.yml.',
    );
  }
  final switches = _switchesOf(args), out = <_Listed>[];
  final o = _Overlay(resolveSlice(name), app, every: args.contains('--every'));
  final scenes = [
    for (final s in o.slice.sceneList)
      if (s.name.toLowerCase().contains(_opt(args, 'only') ?? '')) s.name,
  ];
  final prefs = [
    for (var n = 0; n < 1 << switches.length; n++)
      {
        FrameLooks.key: look,
        for (final (i, s) in switches.indexed)
          if (n >> i & 1 == 1) s: 'off',
      },
  ];
  // The plans of every scene give the passes of the effects first.
  for (final s in scenes) {
    o.learn(s, prefs.first);
  }
  final all = <String>{}, own = <String>{};
  for (final s in scenes) {
    final plain = o.statesOf(s, const {});
    for (final (n, p) in prefs.indexed) {
      final lit = o.statesOf(s, p);
      final only = {
        for (final MapEntry(:key, :value) in lit.entries)
          if (!plain.containsKey(key) &&
              app.containsKey(value.vertex) &&
              app.containsKey(value.pixel))
            key: value,
      };
      out.add((n, s, only));
      if (n > 0) continue;
      all.addAll(lit.keys);
      own.addAll(only.keys);
      stdout.writeln(
        '$name\t$s\t${plain.length} without the look\t${lit.length} with '
        'it\t${only.length} of the look alone',
      );
    }
  }
  stdout.writeln(
    '$name: ${all.length} states with the look, ${own.length} of the look '
    'alone',
  );
  for (final e in o.states.unplaced) {
    stderr.writeln('$name: no plan has a pass for the draws of $e');
  }
  return out;
}

Map<String, ShaderRecord> _recordsOf(String? folders) {
  return {
    if (folders == null) ...appProgramRecords('${mcsmRoot()}/apps/mcsm_player'),
    for (final dir in folders?.split(',') ?? const <String>[])
      for (final MapEntry(:key, :value)
          in (jsonDecode(File('$dir/records.json').readAsStringSync()) as Map)
              .entries)
        key as String: ShaderRecord(
          (value as Map).cast<String, Object?>(),
          null,
        ),
  };
}

/// The list of every overlay so far.
final class _List {
  _List(this._switches)
    : _sets = [
        for (var n = 0; n < 1 << _switches.length; n++)
          (
            off: {
              for (final (i, s) in _switches.indexed)
                if (n >> i & 1 == 1) s,
            },
            scenes: <String, Set<int>>{},
          ),
      ];
  final List<String> _switches;
  final _at = <String, int>{};
  final _states = <PipelineState>[];
  final List<({Set<String> off, Map<String, Set<int>> scenes})> _sets;

  void add(int set, String scene, Map<String, PipelineState> states) {
    if (states.isEmpty) {
      return;
    }
    final name = LookInputs.nameOf(scene.toLowerCase());
    final to = _sets[set].scenes[name] ??= {};
    for (final MapEntry(:key, :value) in states.entries) {
      to.add(
        _at[key] ??= () {
          _states.add(value);
          return _states.length - 1;
        }(),
      );
    }
  }

  PipelineStateList get list => PipelineStateList(_states, _switches, [
    for (final s in _sets)
      (
        off: s.off,
        scenes: {
          for (final MapEntry(:key, :value) in s.scenes.entries)
            key: value.toList(),
        },
      ),
  ]);
}

/// The scenes of one overlay.
final class _Overlay {
  _Overlay(this.dir, Map<String, ShaderRecord> app, {required this.every})
    : slice = SliceIndex(dir),
      _effects = sliceSeasonName(dir) == 's2',
      index = ShaderIndex.load(dir) ?? ShaderIndex.empty(FolderSource(dir)) {
    states = DrawStates(
      (
        index: index,
        library: switch (_effects ? slicePulledSource(dir) : null) {
          final f? => ShaderIndex.loadFrom(f),
          null => null,
        },
        assets: SliceAssets(dir),
      ),
      app,
      _effects ? CookedChoice.forSlice(dir, own: app) : null,
    );
  }

  final String dir;
  final bool every, _effects;
  final SliceIndex slice;
  final ShaderIndex index;
  late final DrawStates states;

  /// The sources by scene.
  final _sources = <String, SliceFrameSource>{};

  /// The last scene with its builder, which keeps the meshes that it read.
  (String, PassSet)? _last;

  PassSet _builderOf(String scene) {
    if (_last case (final s, final b) when s == scene) return b;
    final made = _effects ? EffectPasses(index) : LookPasses(dir);
    _last = (scene, made);
    return made;
  }

  /// Learns the passes of the effects from the plan of [scene].
  void learn(String scene, Map<String, Object?> prefs) {
    if (!_effects) return;
    for (final p in _plans(scene, prefs).$1) {
      states.planned(p, (_) {});
    }
  }

  /// Returns the states of [scene] with the options [prefs] by their JSON.
  Map<String, PipelineState> statesOf(
    String scene,
    Map<String, Object?> prefs,
  ) {
    final out = <String, PipelineState>{};
    void take(PipelineState s) =>
        out[jsonEncode(PipelineStateList([s], const [], const []).toJson())] =
            s;
    final (plans, draws) = _plans(scene, prefs);
    for (final p in plans) {
      states.planned(p, take);
    }
    for (final d in draws) {
      states.listed(d, take, every: every);
    }
    return out;
  }

  /// Returns the plans of [scene] with the draws of its listing. A scene that
  /// the builder cannot plan has none.
  (List<FramePlan>, List<DrawPlan>) _plans(
    String scene,
    Map<String, Object?> options,
  ) {
    final source = _sources[scene] ??= SliceFrameSource(slice, scene);
    final builder = _builderOf(scene)..prefs = RenderPrefs.fromPrefs(options);
    try {
      if (builder is EffectPasses) {
        final plan = builder.build(source);
        final warm = builder.warmScene(source, own: true, post: true);
        final draws = <DrawPlan>[];
        while (warm != null && !warm.done) {
          draws.addAll(warm.next());
        }
        return ([?plan], draws);
      }
      final look = (builder as LookPasses)..shown = scene;
      final frames = FrameBuilder(look);
      return (
        [
          // The agents with a skeleton and without one take other forms.
          for (final posed in const [false, true])
            ?frames.build(_FarSource(source, posed: posed)),
        ],
        const [],
      );
    } on Object catch (e) {
      stderr.writeln('$scene: no plan, $e');
      return (const [], const []);
    }
  }
}

/// The agents of a scene at the origin, seen from far enough to have all of
/// them in view. With [posed] those with a skeleton have a pose.
final class _FarSource implements FrameSource, LookSource {
  _FarSource(this._of, {required this.posed});
  final SliceFrameSource _of;
  final bool posed;

  late final _rigs = {
    for (final a in _of.slice.sceneAgents(_of.scene))
      if (a.json['rig'] is String) a.name,
  };

  @override
  late final List<SceneAgent> agents = [
    for (final a in _of.agents)
      if (posed && _rigs.contains(a.name))
        SceneAgent(
          name: a.name,
          keys: a.keys,
          position: a.position,
          rotation: a.rotation,
          world: a.world,
          meshes: a.meshes,
          bones: (palette) => Float32List(palette.length * 12),
        )
      else
        a,
  ];
  late final _keys = {for (final a in agents) a.name: a.keys};

  @override
  CameraState get camera => CameraState(
    agent: '',
    keys: (_) => null,
    position: const [0, 0, -400],
    rotation: const [0, 0, 0, 1],
    fovDegrees: 90,
    near: 0.1,
    far: 10000,
  );
  @override
  KeyValue get sceneKeys => _of.sceneKeys;
  @override
  double get step => 1 / 30;
  @override
  KeyValue? propKeys(String file) => _of.propKeys(file);
  @override
  GamePrefs? get prefs => _of.prefs;
  @override
  SliceIndex get lookSlice => _of.slice;
  @override
  ValueOf lookValues(String? scene) =>
      (agent, key) => (_keys[agent] ?? _of.sceneKeys)(key);
  @override
  int lookVersion(String agent, String? scene) => 0;
  @override
  KeyMarks? get lookKeyMarks => null;
}
