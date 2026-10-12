/// A bad command line (exit 64).
class UsageError implements Exception {
  UsageError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The command line:
/// `mcsm_player --slice=<dir> [--scene=<name>] [--entry=boot|d1] [--input=<script.json>] [--seed=<n>] [--capture=<out> --at=t1,t2,…] [--size=WxH] [--until=<s>] [--audio=on|off] [--look=telltale|pbr] [--choice=<index>@<s>] [--camera=<ex,ey,ez>:<tx,ty,tz>:<fovY°>] [--glow=on|off]`.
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
    this.camera,
    this.glow,
    this.entry,
    this.input,
    this.seed,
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

  /// A debug view instead of the runtime's camera: eye and target in the
  /// Telltale world frame, vertical field of view in degrees (e.g. a sun
  /// check, plan 3g Task 6); null: the scene's cameras.
  final ({List<double> eye, List<double> target, double fovDegrees})? camera;

  /// The glow render feature (REPORT-glow §3.2: feature 4, on on PC);
  /// `--glow=off` for comparisons.
  final bool glow;

  /// `boot`: the game's own Lua (GameSession, the slice entry); `d1`: SP3's
  /// D1 driver.
  final String entry;

  /// An input script (mcsm_game's InputScript) fed to the session.
  final String? input;

  /// The session's time source in capture runs (`os.time`, `RandomSeed(0)`).
  final int seed;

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
        'camera',
        'glow',
        'entry',
        'input',
        'seed',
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
      switch (opts['camera']) {
        null => null,
        final v => () {
          final parts = v.split(':');
          List<double> vec(String s) {
            final xs = [for (final x in s.split(',')) double.tryParse(x)];
            if (xs.length != 3 || xs.contains(null)) {
              throw UsageError('--camera wants x,y,z, got "$s"');
            }
            return [for (final x in xs) x!];
          }

          if (parts.length != 3) {
            throw UsageError('--camera wants <eye>:<target>:<fovY>, got "$v"');
          }
          return (
            eye: vec(parts[0]),
            target: vec(parts[1]),
            fovDegrees: num(parts[2], '--camera fovY'),
          );
        }(),
      },
      switch (opts['glow'] ?? 'on') {
        'on' => true,
        'off' => false,
        final v => throw UsageError('--glow wants on or off, got "$v"'),
      },
      switch (opts['entry'] ?? 'boot') {
        final v && ('boot' || 'd1') => v,
        final v => throw UsageError('--entry wants boot or d1, got "$v"'),
      },
      opts['input'],
      int.tryParse(opts['seed'] ?? '0') ??
          (throw UsageError('--seed wants an integer')),
    );
  }
}
