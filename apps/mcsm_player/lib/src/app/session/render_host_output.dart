part of 'render_host.dart';

/// The renderer's last pass as a registered FrameOutput draws it, while the
/// output is active, in place of the copy of the back buffer.
final class _Output {
  _Output(this._host);

  final RenderHost _host;

  /// The output's state in this renderer, made at its first active frame.
  FrameOutputRenderer? _state;
  bool _displayValues = false;

  /// The run's own render options as last set.
  Map<String, String> _prefs = const {};

  // alloc-cold: once per renderer
  void open(PlanKind kind, Map<String, Object?> given) {
    final prefs = _prefs = {
      for (final MapEntry(:key, :value) in given.entries)
        if (value != null) key: '$value',
    };
    // S1's back buffer holds display values, S2's linear light.
    _displayValues = kind == PlanKind.ttEffects;
    final o = FrameOutputs.output;
    o?.addListener(_changed);
    if ((o?.active ?? false) || !volumesWritable) _host.setPrefs(prefs);
  }

  void close() {
    FrameOutputs.output?.removeListener(_changed);
    _state?.close();
    _state = null;
  }

  /// Returns [prefs] for the plan makers as the output gives them, with the
  /// limits of the GPU.
  // alloc-cold: a change of the render options
  Map<String, String> prefsOf(Map<String, String> prefs) {
    _prefs = prefs;
    final out = FrameOutputs.renderPrefs(prefs);
    return volumesWritable ? out : {...out, FrameLooks.noVolumesKey: '1'};
  }

  // alloc-cold: a change of the output
  void _changed() => _host.setPrefs(_prefs);

  /// Returns the output's program for the next frame, or null for the copy.
  PresentProgram? next() {
    final o = FrameOutputs.output;
    if (o == null || !o.active) return null;
    // alloc-cold: the output's first frame in this renderer
    final s = _state ??= o.open(displayValues: _displayValues);
    return s.next(brightnessExponent(brightnessOf(_prefs)));
  }
}

extension RenderHostValues on RenderHost {
  /// Whether the frames hold display values, as in scenes with baked light.
  bool get displayValues => _output._displayValues;
}

extension _RenderHostOutput on RenderHost {
  Future<bool> _runPlan(FramePlan plan) {
    ProgramLog.shared?.frame(plan);
    return runner.run(
      plan,
      present: TargetNames.backbuffer,
      output: _output.next(),
    );
  }

  /// The passes and draws of [plan] that use the program that the error [e]
  /// finds missing, for the log line of a failed frame.
  // alloc-cold: a failed frame only
  String _users(FramePlan plan, Object e) {
    final id = RegExp(r'shader (\S+) is not bundled').firstMatch('$e')?[1];
    if (id == null) return '';
    final users = <String>{
      for (final p in plan.passes)
        if (p is RenderPassPlan)
          for (final d in p.allDraws)
            if (d.vertex == id || d.pixel == id) '${p.name}: ${d.label}',
    };
    return users.isEmpty ? '' : '; drawn by ${users.take(12).join(', ')}';
  }
}
