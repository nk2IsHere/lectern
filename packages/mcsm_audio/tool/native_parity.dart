/// Writes a scripted session for the native mixer's parity check (dev only;
/// mcsm_audio_out native/mixer/examples/parity.rs replays it): the model
/// blob, a command script over many of the slice's events and snapshots
/// (starts with voices and resyncs, parameters, volumes, pauses, stops), the
/// decoded PCM the session played (ffmpeg, into [--cache]) and the Dart
/// engine's render of it.
///
/// usage: `dart run tool/native_parity.dart <slice> <out dir>`
/// `[--every=n] [--offset=k] [--limit=n] [--seed=n] [--cache=dir] [--spatial]`
/// `[--expect=<checksum>]` `[--only=<regex>]` `[--session=<jsonl>]`
/// (--spatial: only events whose sound depends on their 3D position;
/// --only: only the events whose path matches; --session: a recorded
/// session's commands in place of the generated script;
/// --expect: fail unless the render's checksum, FNV-1a 64 of its float32
/// bytes, is this one: CI's synthetic session has one checksum on every
/// platform, as the maths is portable).
/// Waveforms and voice lines ending in `.f32` are raw float32 PCM, used as
/// they are (tool/synthetic_slice.dart writes such a slice for CI).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:mcsm_audio/mcsm_audio.dart';

String? _opt(List<String> args, String name) => args
    .where((a) => a.startsWith('--$name='))
    .map((a) => a.substring(name.length + 3))
    .firstOrNull;

void main(List<String> args) {
  final pos = args.where((a) => !a.startsWith('--')).toList();
  final slice = pos[0], out = pos[1];
  Directory(out).createSync(recursive: true);
  final every = int.parse(_opt(args, 'every') ?? '1');
  final offset = int.parse(_opt(args, 'offset') ?? '0');
  final limit = int.parse(_opt(args, 'limit') ?? '1000000');
  final seed = int.parse(_opt(args, 'seed') ?? '0');
  final only = switch (_opt(args, 'only')) {
    final String r => RegExp(r),
    null => null,
  };
  final cache =
      _opt(args, 'cache') ?? '${Directory.systemTemp.path}/mcsm-pcm-cache';
  Directory(cache).createSync(recursive: true);
  final audio = SliceAudio.load(slice);
  final sw = Stopwatch()..start();
  final blob = audio.blob();
  stdout.writeln('blob: ${blob.length} bytes in ${sw.elapsedMilliseconds} ms');
  File('$out/model.bin').writeAsBytesSync(blob);

  final pcm = <String, (String, int, int)>{};
  (String, int, int)? decode(String src, {int? channels, int? rate}) {
    final hit = pcm[src];
    if (hit != null) return hit;
    // Raw float32 (tool/synthetic_slice.dart): as it is; mono 48 kHz
    // unless the bank says otherwise.
    if (src.endsWith('.f32'))
      return pcm[src] = (src, channels ?? 1, rate ?? 48000);
    var ch = channels, r = rate;
    if (ch == null || r == null) {
      final p = Process.runSync('ffprobe', [
        '-v', 'error', '-select_streams', 'a:0', '-show_entries', //
        'stream=channels,sample_rate', '-of', 'csv=p=0', src,
      ]);
      if (p.exitCode != 0) return null;
      final f = (p.stdout as String).trim().split(',');
      r = int.parse(f[0]);
      ch = int.parse(f[1]);
    }
    final key = '$cache/${src.hashCode.toRadixString(16)}_${ch}_$r.f32';
    if (!File(key).existsSync()) {
      final res = Process.runSync('ffmpeg', [
        '-v', 'error', '-y', '-i', src, '-f', 'f32le', //
        // ffmpeg's -ac 4 remixes quad to 4.0 (FL FR FC BC); quad stays.
        if (ch <= 2) ...['-ac', '$ch'], '-ar', '$r', key,
      ]);
      if (res.exitCode != 0) return null;
    }
    return pcm[src] = (key, ch, r);
  }

  PcmSource? load(String src, {int? channels, int? rate}) {
    if (!File(src).existsSync()) return null;
    final d = decode(src, channels: channels, rate: rate);
    if (d == null) return null;
    final b = File(d.$1).readAsBytesSync();
    return MemoryPcmSource(
      b.buffer.asFloat32List(b.offsetInBytes, b.lengthInBytes ~/ 4),
      channels: d.$2,
      sampleRate: d.$3,
    );
  }

  final voiceDir = '$slice/audio/voice';
  final engine = fmodEngine(
    audio.banks,
    audio.mixer(),
    (w) => w.path == null
        ? null
        : load(w.path!, channels: w.channels, rate: w.rate),
    voices: (f) => load('$voiceDir/$f'),
    seed: seed,
  );

  // The script.
  final events = <String, EventDef>{};
  for (final b in audio.banks) {
    for (final MapEntry(:key, :value) in b.byPath.entries) {
      events.putIfAbsent(key, () => value);
    }
  }
  final snapshots = {
    for (final b in audio.banks)
      for (final d in b.byPath.values)
        if (d.isMixState && d.path != null) d.path!: d,
  };
  final voices = Directory(voiceDir).existsSync()
      ? (Directory(voiceDir)
            .listSync()
            .whereType<File>()
            .map((f) => f.uri.pathSegments.last)
            .toList()
          ..sort())
      : <String>[];
  final rnd = math.Random(seed + 7);
  // 3D events move around the listener (their own generator, so the rest of
  // the script stays as it was).
  final rnd3 = math.Random(seed + 11);
  // Cone angles from their own generator too.
  final rnd4 = math.Random(seed + 13);
  final script = <(int, AudioCommand)>[];
  const step = 12000;
  var k = 0, t = 0;
  final paths = events.entries
      .where((e) => !e.value.isMixState)
      .where((e) => !args.contains('--spatial') || e.value.spatial)
      .where((e) => only == null || only.hasMatch(e.key))
      .toList();
  for (var i = offset; i < paths.length && k < limit; i += every, k++) {
    final MapEntry(key: path, value: def) = paths[i];
    t = k * step;
    final programmer = '${audio.eventJson(path)}'.contains('programmer');
    final voice = programmer && voices.isNotEmpty
        ? voices[k % voices.length]
        : null;
    script.add((
      t,
      k % 5 == 4
          ? startChannel(k, path, seek: 0.7, resync: 0.5, voice: voice)
          : startChannel(k, path, voice: voice),
    ));
    for (final p in def.parameters) {
      final v = p.minimum + (p.maximum - p.minimum) * rnd.nextDouble();
      script.add((t + 14400 + rnd.nextInt(9600), SetParameter(k, p.name, v)));
    }
    if (def.spatial) {
      for (final dt in [0, 9600, 28800, 43200]) {
        script.add((
          t + dt,
          SetSpatial(
            k,
            rnd3.nextDouble() * 360 - 180,
            rnd3.nextDouble() * 30,
            rnd4.nextDouble() * 180,
          ),
        ));
      }
    }
    if (k % 3 == 0) script.add((t + 19200, channelVolume(k, 0.5)));
    if (k % 7 == 0) {
      script.add((t + 24000, SetPaused(k, true)));
      script.add((t + 38400, SetPaused(k, false)));
    }
    script.add((
      t + 72000,
      k.isEven
          ? stopChannel(k, immediate: k % 4 == 0)
          : StopEvent(k, fade: rnd.nextBool()),
    ));
  }
  var sid = 1000000, st = 0;
  for (final MapEntry(key: path, value: def) in snapshots.entries) {
    script.add((st, StartSnapshot(sid, path)));
    for (final p in def.parameters) {
      script.add((
        st + 9600,
        SetSnapshotParameter(
          sid,
          p.name,
          p.minimum + (p.maximum - p.minimum) * rnd.nextDouble(),
        ),
      ));
    }
    script.add((st + 96000, StopSnapshot(sid)));
    sid++;
    st += 48000;
  }
  // Voice ducking: both voice buses' sidechain taps feed the SFX and music
  // compressors in the same blocks, under SFX events.
  {
    final sfx = [
      for (final e in paths)
        if ((e.value.inputBus?.outputPath ?? '').startsWith('bus:/SFX')) e.key,
    ];
    var id = 2000000;
    var at = math.max(t, st) + 96000;
    for (var v = 0; v < 8 && v < voices.length && sfx.isNotEmpty; v++) {
      for (final path in [
        'event:/Langs/Character 2D',
        'event:/Langs/Character 2D_Side',
      ]) {
        if (events.containsKey(path))
          script.add((
            at,
            startChannel(
              id++,
              path,
              voice: voices[(v * 3 + path.length) % voices.length],
            ),
          ));
      }
      script.add((at + 2400, StartEvent(id++, sfx[(v * 7) % sfx.length])));
      at += 144000;
    }
    t = at;
  }
  // Polyphony: every event with a limit started two past it, 0.1 s apart.
  if (!args.contains('--spatial')) {
    var id = 3000000;
    var at = t;
    for (final MapEntry(key: path) in paths) {
      final max = (audio.eventJson(path)?['maxPolyphony'] as num?)?.toInt();
      if (max == null || !polyphonyLimited(max)) continue;
      for (var n = 0; n < max + 2; n++) {
        script.add((at + n * 4800, StartEvent(id++, path)));
      }
      at += 4800 * (max + 2) + 96000;
    }
    t = at;
  }
  // --session: a recorded session's commands (route_audio.dart's or the
  // player's audio_session.jsonl) in place of the generated script.
  if (_opt(args, 'session') case final path?) {
    script.clear();
    for (final line in File(path).readAsLinesSync()) {
      if (line.isEmpty) continue;
      final j = jsonDecode(line) as Map<String, Object?>;
      script.add((j['f']! as int, commandFromJson((j['c']! as Map).cast())));
    }
    t = script.map((c) => c.$1).fold(0, math.max);
    st = 0;
  }
  // In time order; commands at the same frame keep their order (a start
  // before its first 3D position).
  final order = {for (final (i, c) in script.indexed) c: i};
  script.sort((a, b) {
    final k = a.$1.compareTo(b.$1);
    return k != 0 ? k : order[a]!.compareTo(order[b]!);
  });
  final total = math.max(t, st) + 4 * 48000;
  final lines = StringBuffer();
  for (final (at, c) in script) {
    engine.schedule(c, at: at);
    lines.writeln(_line(at, c, voiceDir));
  }
  File('$out/script.tsv').writeAsStringSync(lines.toString());

  sw.reset();
  final f = File('$out/dart.f32').openSync(mode: FileMode.write);
  var sum = 0xcbf29ce484222325;
  while (engine.position < total) {
    final n = math.min(1024, total - engine.position);
    final b = engine.render(n);
    final bytes = b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes);
    for (final x in bytes) {
      sum = (sum ^ x) * 0x100000001b3;
    }
    f.writeFromSync(bytes);
  }
  f.closeSync();
  String hex32(int v) => v.toRadixString(16).padLeft(8, '0');
  final checksum = hex32(sum >>> 32) + hex32(sum & 0xffffffff);
  stdout.writeln(
    'dart render: ${(total / 48000).toStringAsFixed(1)} s in ${sw.elapsedMilliseconds} ms; $k events, ${script.length} commands; checksum $checksum',
  );
  final expect = _opt(args, 'expect');
  if (expect != null && expect != checksum) {
    stderr.writeln('render checksum $checksum, expected $expect');
    exitCode = 1;
  }
  File('$out/pcm.tsv').writeAsStringSync(
    [
      for (final MapEntry(:key, value: (file, ch, r)) in pcm.entries)
        '$key\t$file\t$ch\t$r',
    ].join('\n'),
  );
  File(
    '$out/problems.txt',
  ).writeAsStringSync((engine.problems.toList()..sort()).join('\n'));
  const r = telltaleRules;
  File('$out/meta.txt').writeAsStringSync(
    '$seed $total ${r.reportLag} ${r.lateStartMinimum} '
    '${r.wholeMsLengths ? 1 : 0}\n',
  );
}

String _line(int at, AudioCommand c, String voiceDir) {
  // at op id value seek has_late late flag keep_tail name sound via
  String row(
    int op, {
    double value = 0,
    double seek = 0,
    double? late,
    bool flag = false,
    double? keepTail,
    String name = '-',
    String sound = '-',
    String via = '-',
  }) => [
    at,
    op,
    c.id,
    value,
    seek,
    late == null ? 0 : 1,
    late ?? 0,
    flag ? 1 : 0,
    keepTail ?? -1,
    name,
    sound,
    via,
  ].join('\t');
  return switch (c) {
    StartEvent(:final path, :final seek, :final sound, :final late) => row(
      1,
      seek: seek,
      late: late,
      name: path,
      sound: sound == null ? '-' : '$voiceDir/$sound',
    ),
    SetParameter(:final name, :final value) => row(
      2,
      value: value,
      name: name.toLowerCase(),
    ),
    SetVolume(:final volume, :final keepTail) => row(
      3,
      value: volume,
      keepTail: keepTail,
    ),
    StopEvent(:final fade, :final keepTail, :final viaParameter) => row(
      4,
      flag: !fade,
      keepTail: keepTail,
      via: viaParameter?.toLowerCase() ?? '-',
    ),
    SetPaused(:final paused) => row(5, flag: paused),
    StartSnapshot(:final path) => row(7, name: path),
    SetSnapshotParameter(:final name, :final value) => row(
      8,
      value: value,
      name: name.toLowerCase(),
    ),
    StopSnapshot() => row(9),
    SetSpatial(:final azimuth, :final distance, :final cone) => row(
      12,
      value: azimuth,
      seek: distance,
      late: cone,
    ),
  };
}
