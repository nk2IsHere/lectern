/// A bad command line (exit 64).
class UsageError implements Exception {
  UsageError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The command line:
/// `mcsm_player --slice=<dir> [--scene=<name>] [--capture=<out> --at=t1,t2,…] [--size=WxH] [--until=<s>] [--audio=on|off] [--look=telltale|pbr] [--choice=<index>@<s>]`.
class PlayerArgs {
  PlayerArgs._(
    this.slice,
    this.scene,
    this.capture,
    this.at,
    this.width,
    this.height,
    this.until,
    this.audio,
    this.telltaleLook,
    this.choice,
  );

  final String slice, scene;

  /// Capture mode's output directory; null for real time.
  final String? capture;

  /// Capture times in runtime seconds, sorted, unique.
  final List<double> at;
  final int width, height;

  /// Stop after this many seconds (default: when the driver ends).
  final double? until;

  /// Play (real time) or render (capture: `audio.wav`) the audio.
  final bool audio;

  /// S1's look (mcsm_look's TtMesh materials, default) or flutter_scene's PBR
  /// default (`--look=pbr`, for comparison).
  final bool telltaleLook;

  /// D1's first choice picked at a runtime time (index 0–3, seconds); null:
  /// the default on timeout.
  final (int, double)? choice;

  String get scenePath => '$slice/scenes/$scene.fscene';

  static PlayerArgs parse(List<String> argv) {
    final opts = <String, String>{};
    for (final a in argv) {
      final m = RegExp(r'^--([a-z]+)=(.*)$').firstMatch(a);
      if (m == null) throw UsageError('bad argument "$a"');
      if (!const {
        'slice',
        'scene',
        'capture',
        'at',
        'size',
        'until',
        'audio',
        'look',
        'choice',
      }.contains(m[1])) {
        throw UsageError('unknown option --${m[1]}');
      }
      opts[m[1]!] = m[2]!;
    }
    final slice = opts['slice'] ?? (throw UsageError('--slice is required'));
    final trimmed = slice.endsWith('/')
        ? slice.substring(0, slice.length - 1)
        : slice;
    double num(String s, String what) =>
        double.tryParse(s) ?? (throw UsageError('$what: "$s" is not a number'));
    final at = <double>{
      for (final t in (opts['at'] ?? '').split(',').where((t) => t.isNotEmpty))
        num(t, '--at'),
    }.toList()..sort();
    if (at.isNotEmpty && opts['capture'] == null) {
      throw UsageError('--at needs --capture');
    }
    var (w, h) = (1280, 720);
    if (opts['size'] case final s?) {
      final m =
          RegExp(r'^(\d+)x(\d+)$').firstMatch(s) ??
          (throw UsageError('--size wants WxH, got "$s"'));
      (w, h) = (int.parse(m[1]!), int.parse(m[2]!));
    }
    return PlayerArgs._(
      trimmed,
      opts['scene'] ?? trimmed.split('/').last,
      opts['capture'],
      at,
      w,
      h,
      opts['until'] == null ? null : num(opts['until']!, '--until'),
      switch (opts['audio'] ?? 'on') {
        'on' => true,
        'off' => false,
        final v => throw UsageError('--audio wants on or off, got "$v"'),
      },
      switch (opts['look'] ?? 'telltale') {
        'telltale' => true,
        'pbr' => false,
        final v => throw UsageError('--look wants telltale or pbr, got "$v"'),
      },
      switch (opts['choice']) {
        null => null,
        final v => switch (RegExp(r'^([0-3])@(.+)$').firstMatch(v)) {
          final m? => (int.parse(m[1]!), num(m[2]!, '--choice')),
          _ => throw UsageError('--choice wants <0-3>@<seconds>, got "$v"'),
        },
      },
    );
  }
}
