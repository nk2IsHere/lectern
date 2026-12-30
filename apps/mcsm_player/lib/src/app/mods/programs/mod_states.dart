// The pipeline states that the look of a mod asks for, made ahead of play.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:lectern_mod/host.dart' show PipelineStates;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';

/// Makes the states of one look at a time, as only one look is on.
final class ModStates {
  ModStates({LookStates? states, bool Function()? supported, this.load = _load})
    : _of = states,
      _supported = supported ?? (() => StateMaker.supported);
  static final shared = ModStates();

  final LookStates? _of;
  LookStates get _states => _of ?? LookStates.shared;
  final bool Function() _supported;

  /// Loads the programs that the states are of.
  final Future<void> Function() load;
  static Future<void> _load() async {
    if (FramePrograms.loaded == null) {
      await FramePrograms.load(rootBundle.load, rootBundle.loadString);
    }
  }

  /// The mod whose states are made, and its last wish.
  String? _mod, _folder;
  PipelineStates? _wish;
  bool _loading = false;

  /// The lists by their file, read once.
  final _lists = <String, PipelineStateList?>{};

  /// How many states of the mod [id] are made while it goes on.
  ({int done, int all})? progressOf(String id) =>
      id == _mod ? _states.progress : null;

  /// Takes the wish of the mod [id] in [folder], null for none.
  void wish(String id, String folder, PipelineStates? wish) {
    if (!_supported() || wish == null && id != _mod) return;
    _mod = id;
    _folder = folder;
    _wish = wish;
    if (wish == null) return _states.stop();
    unawaited(_start());
  }

  Future<void> _start() async {
    if (_loading) return;
    _loading = true;
    try {
      await load();
      final wish = _wish;
      final wanted = wish == null ? null : _statesOf(wish);
      if (wanted == null) return _states.stop();
      _states.start(wanted.states, wanted.scenes);
    } on Object {
      // The frames make the states then, and the renderer reports the problem.
    } finally {
      _loading = false;
    }
  }

  ({List<PipelineState> states, Map<String, List<int>> scenes})? _statesOf(
    PipelineStates wish,
  ) {
    final id = _mod!, path = '$_folder/${wish.file}';
    final list = _lists.putIfAbsent(path, () => _read(path, id));
    final scenes = list?.scenesFor(wish.off.contains);
    if (list == null || scenes == null) return null;
    return (states: list.statesWith(wish.reflections), scenes: scenes);
  }

  // The programs of a mod that is a file have its id in front.
  static PipelineStateList? _read(String path, String id) {
    try {
      final all = PipelineStateList.fromJson(
        (jsonDecode(File(path).readAsStringSync()) as Map).cast(),
      );
      return all.named((program) {
        final own = '$id:$program';
        return FramePrograms.loaded?.has(own) ?? false ? own : program;
      });
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }
}
