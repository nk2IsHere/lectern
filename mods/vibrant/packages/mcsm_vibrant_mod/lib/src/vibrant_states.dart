// The pipeline states that the look's scenes draw with, for the player to make
// them before play.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart';

import 'vibrant_bounce.dart';
import 'vibrant_fog.dart';
import 'vibrant_look.dart';

/// The list of the look's pipeline states, `look/states.json` of the mod, which
/// mcsm_game's `tool/pipeline_states.dart` writes.
final class VibrantStates {
  VibrantStates(this._list);
  final PipelineStateList _list;

  /// The options that choose programs by being off, the `--switches` of the tool
  /// that writes the list.
  static const switches = [
    vibrantBounceKey,
    vibrantShaftsKey,
    vibrantReflectionsKey,
  ];

  // alloc-cold: once per run with the look on.
  /// Reads the list of the mod in [folder], or null without a readable one.
  static VibrantStates? read(String folder) {
    try {
      final text = File('$folder/look/states.json').readAsStringSync();
      return VibrantStates(
        PipelineStateList.fromJson((jsonDecode(text) as Map).cast()),
      );
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  // alloc-cold: a change of the player's options.
  /// Returns the scenes with their states for the player's options [prefs] and
  /// the states of the list, or null while the look is off. With High
  /// reflections the states march longer.
  ({List<PipelineState> states, Map<String, List<int>> scenes})? statesFor(
    Map<String, Object?> prefs,
  ) {
    if (prefs[FrameLooks.key] != vibrantId) return null;
    final scenes = _list.scenesFor(
      (o) =>
          prefs[o] == 'off' ||
          o == vibrantShaftsKey && prefs[FrameLooks.noVolumesKey] == '1',
    );
    if (scenes == null) return null;
    final long = prefs[vibrantReflectionsKey] == 'high';
    return (states: long ? _long : _list.states, scenes: scenes);
  }

  late final _long = [for (final s in _list.states) longReflections(s)];

  /// Returns [s] with the longer march of High reflections in the place of the
  /// one of Medium.
  static PipelineState longReflections(PipelineState s) =>
      s.pixel.startsWith('mesh/mesh_lit') ||
          s.pixel.startsWith('mesh/mesh_water')
      ? s.withConstant(mirrorConstant, 1, 2)
      : s.pixel == 'post/mirror_trace.frag'
      ? s.withConstant(0, mirrorSteps.$1, mirrorSteps.$2)
      : s;
}
