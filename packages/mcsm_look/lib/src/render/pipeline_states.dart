// The pipeline states that the scenes of the game draw with, as data. A tool
// lists them from the slices (mcsm_game's tool/pipeline_states.dart) and the
// player makes them ahead of play.
import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart';

import 'builder/look_mirror.dart' show mirrorConstant, mirrorSteps;

/// An input of a vertex stage with its name in the shader, the name of its
/// format among the vertex formats of flutter_gpu and its offset.
typedef StateInput = ({String name, String format, int offset});

/// A vertex buffer of a state with the bytes of a vertex and its inputs.
typedef StateBuffer = ({int stride, List<StateInput> inputs});

/// The formats of the targets of a pass with their sample count.
typedef StateTargets = ({List<String> colors, String? depth, int samples});

/// The choices of a draw and its pass from which the engine makes one pipeline
/// state.
final class PipelineState {
  const PipelineState({
    required this.vertex,
    required this.pixel,
    required this.pulled,
    required this.constants,
    required this.buffers,
    required this.state,
    required this.targets,
  });

  /// The programs as a draw plan has them. A draw of depth alone has the empty
  /// pixel stage of the runner.
  final String vertex, pixel;

  /// True for a draw with the pulled forms of its programs, which has no vertex
  /// buffers.
  final bool pulled;

  /// The specialization constants of both stages, or null for stages without
  /// any.
  final Float32List? constants;
  final List<StateBuffer> buffers;
  final DrawState state;
  final StateTargets targets;

  /// Returns this state with the names that [of] gives its programs.
  PipelineState named(String Function(String program) of) => PipelineState(
    vertex: of(vertex),
    pixel: of(pixel),
    pulled: pulled,
    constants: constants,
    buffers: buffers,
    state: state,
    targets: targets,
  );

  /// Returns this state with the value [to] in the place of the value [from] of
  /// the constant [id], or this one where the constant has another value.
  PipelineState withConstant(int id, double from, double to) {
    final had = constants;
    if (from == to || had == null || had.length <= id || had[id] != from) {
      return this;
    }
    return PipelineState(
      vertex: vertex,
      pixel: pixel,
      pulled: pulled,
      constants: Float32List.fromList(had)..[id] = to,
      buffers: buffers,
      state: state,
      targets: targets,
    );
  }
}

/// The states of the scenes for the options of the player that choose
/// programs. The JSON holds each distinct part of a state once.
final class PipelineStateList {
  PipelineStateList(this.states, this.switches, this.sets);

  /// Every state of the list, each once.
  final List<PipelineState> states;

  /// The options that choose programs by being off or not.
  final List<String> switches;

  /// The places in [states] of each scene's states by the scene's file in lower
  /// case without its extension, with the [switches] that are off for them.
  final List<({Set<String> off, Map<String, List<int>> scenes})> sets;

  static const version = 1;

  /// Returns the scenes with their states while the [switches] are off as [isOff]
  /// gives it, or null without a set for that.
  Map<String, List<int>>? scenesFor(bool Function(String option) isOff) {
    for (final s in sets) {
      if (switches.every((o) => isOff(o) == s.off.contains(o))) return s.scenes;
    }
    return null;
  }

  /// Returns the same list with the name that [of] gives each program.
  PipelineStateList named(String Function(String program) of) =>
      PipelineStateList([for (final s in states) s.named(of)], switches, sets);

  /// Returns the states for the [reflections] that a look asks for, 1 for a
  /// short march and 2 for a long one, as SurfaceLook has them. The list holds
  /// the short ones. The long ones differ in their constants alone.
  List<PipelineState> statesWith(int reflections) =>
      reflections < 2 ? states : _long;
  late final _long = [for (final s in states) _longReflections(s)];

  static PipelineState _longReflections(PipelineState s) =>
      s.pixel.startsWith('mesh/mesh_lit') ||
          s.pixel.startsWith('mesh/mesh_water')
      ? s.withConstant(mirrorConstant, 1, 2)
      : s.pixel == 'post/mirror_trace.frag'
      ? s.withConstant(0, mirrorSteps.$1, mirrorSteps.$2)
      : s;

  /// Returns the places in [states] of the states of [scenes], those of the
  /// scenes [first] in their order before the others, each once.
  static List<int> order(
    Map<String, List<int>> scenes, {
    Iterable<String> first = const [],
  }) {
    final out = <int>{};
    for (final s in first) {
      out.addAll(scenes[s] ?? const []);
    }
    for (final s in scenes.values) {
      out.addAll(s);
    }
    return out.toList();
  }

  Map<String, Object?> toJson() {
    final programs = _Pool(), constants = _Pool(), buffers = _Pool();
    final draws = _Pool(), targets = _Pool();
    return {
      'version': version,
      // The states come first, which fills the pools.
      'states': [
        for (final s in states)
          [
            programs.of(s.vertex),
            programs.of(s.pixel),
            s.pulled ? 1 : 0,
            constants.of(s.constants?.toList()),
            buffers.of([
              for (final b in s.buffers)
                [
                  b.stride,
                  for (final i in b.inputs) [i.name, i.format, i.offset],
                ],
            ]),
            draws.of(_stateJson(s.state)),
            targets.of([s.targets.colors, s.targets.depth, s.targets.samples]),
          ],
      ],
      'programs': programs.values,
      'constants': constants.values,
      'buffers': buffers.values,
      'draws': draws.values,
      'targets': targets.values,
      'switches': switches,
      'sets': [
        for (final s in sets) {'off': s.off.toList(), 'scenes': s.scenes},
      ],
    };
  }

  /// Reads the form of [toJson]. Throws a [FormatException] for another version.
  factory PipelineStateList.fromJson(Map<String, Object?> j) {
    if (j['version'] != version) {
      throw FormatException(
        'The list of pipeline states has version ${j['version']}, not '
        '$version.',
      );
    }
    List<T> pool<T>(String name, T Function(Object?) read) => [
      for (final v in j[name]! as List) read(v),
    ];
    final programs = pool('programs', (v) => v! as String);
    final constants = pool(
      'constants',
      (v) => v == null
          ? null
          : Float32List.fromList([
              for (final c in v as List) (c as num).toDouble(),
            ]),
    );
    final buffers = pool('buffers', _buffersOf);
    final draws = pool('draws', (v) => _stateOf(v! as List));
    final targets = pool('targets', (v) {
      final [colors, depth, samples] = v! as List;
      return (
        colors: (colors as List).cast<String>(),
        depth: depth as String?,
        samples: samples as int,
      );
    });
    return PipelineStateList(
      [
        for (final s in j['states']! as List)
          if ((s as List).cast<int>() case [
            final v,
            final p,
            final pulled,
            final c,
            final b,
            final d,
            final t,
          ])
            PipelineState(
              vertex: programs[v],
              pixel: programs[p],
              pulled: pulled == 1,
              constants: constants[c],
              buffers: buffers[b],
              state: draws[d],
              targets: targets[t],
            ),
      ],
      (j['switches']! as List).cast<String>(),
      [
        for (final s in j['sets']! as List)
          (
            off: {...((s as Map)['off'] as List).cast<String>()},
            scenes: {
              for (final MapEntry(:key, :value) in (s['scenes'] as Map).entries)
                key as String: (value as List).cast<int>(),
            },
          ),
      ],
    );
  }

  static List<StateBuffer> _buffersOf(Object? v) => [
    for (final b in v! as List)
      (
        stride: (b as List).first as int,
        inputs: [
          for (final i in b.skip(1))
            (
              name: (i as List)[0] as String,
              format: i[1] as String,
              offset: i[2] as int,
            ),
        ],
      ),
  ];

  static List<Object?> _stateJson(DrawState s) => [
    s.cull,
    s.frontCounterClockwise,
    s.depthTest,
    s.depthWrite,
    s.depthFunc,
    s.topology,
    if (s.stencil case final t?)
      [t.func, t.passOp, t.readMask, t.writeMask]
    else
      null,
    for (final b in s.blends) [b.enabled, b.color, b.alpha, b.writeMask],
  ];

  static DrawState _stateOf(List<Object?> v) => DrawState(
    cull: v[0]! as String,
    frontCounterClockwise: v[1]! as bool,
    depthTest: v[2]! as bool,
    depthWrite: v[3]! as bool,
    depthFunc: v[4]! as String,
    topology: v[5]! as String,
    stencil: switch (v[6]) {
      [
        final String func,
        final String passOp,
        final int read,
        final int write,
      ] =>
        Stencil(func: func, passOp: passOp, readMask: read, writeMask: write),
      _ => null,
    },
    blends: [
      for (final b in v.skip(7))
        if (b case [
          final bool enabled,
          final List<Object?> color,
          final List<Object?> alpha,
          final int mask,
        ])
          Blend(
            enabled: enabled,
            color: color.cast<String>(),
            alpha: alpha.cast<String>(),
            writeMask: mask,
          ),
    ],
  );
}

/// The distinct values of one part of the states, by their JSON.
final class _Pool {
  final _at = <String, int>{};
  final values = <Object?>[];

  int of(Object? value) => _at['$value'] ??= () {
    values.add(value);
    return values.length - 1;
  }();
}
