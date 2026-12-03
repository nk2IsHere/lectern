/// Replays a capture's audio session (`audio_session.jsonl`, written by the
/// player's capture with MCSM_AUDIO_SESSION=1) through the Dart engine and
/// reports levels: the master per window, each bus, and each event path
/// (its own output before its bus, while it plays). Dev only: waveforms and
/// voices are decoded with ffmpeg into [--cache] (levels, not bits).
///
/// usage: `dart run tool/session_levels.dart <slice> <session.jsonl>`
/// `[--wav=out.wav] [--window=seconds] [--solo=regex] [--mute=regex]`
/// `[--from=s] [--until=s] [--cache=dir] [--top=n] [--master]`
/// (--solo/--mute keep or drop events whose path matches; snapshots always
/// play. --master: only the master, through the engine's own render, which
/// also runs S2's 5.1 strips; the per-event meters assume stereo strips.)
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import 'ffmpeg_input.dart';

String? _opt(List<String> args, String name) => args
    .where((a) => a.startsWith('--$name='))
    .map((a) => a.substring(name.length + 3))
    .firstOrNull;

String _db(double sumSq, int n) => n == 0 || sumSq <= 0
    ? '  -inf'
    : (10 * math.log(sumSq / n) / math.ln10).toStringAsFixed(1).padLeft(6);

String _pk(double p) => p <= 0
    ? '  -inf'
    : (20 * math.log(p) / math.ln10).toStringAsFixed(1).padLeft(6);

class _Meter {
  double sum = 0, peak = 0;
  int n = 0;
  void add(Float32List b, [int from = 0, int? to]) {
    for (var i = from; i < (to ?? b.length); i++) {
      final v = b[i];
      sum += v * v;
      final a = v.abs();
      if (a > peak) peak = a;
    }
    n += (to ?? b.length) - from;
  }
}

void main(List<String> args) {
  final pos = args.where((a) => !a.startsWith('--')).toList();
  final slice = pos[0], sessionPath = pos[1];
  final window = double.parse(_opt(args, 'window') ?? '5');
  final solo = _opt(args, 'solo')?.let(RegExp.new);
  final mute = _opt(args, 'mute')?.let(RegExp.new);
  final top = int.parse(_opt(args, 'top') ?? '40');
  final cache =
      _opt(args, 'cache') ?? '${Directory.systemTemp.path}/mcsm-pcm-cache';
  Directory(cache).createSync(recursive: true);
  final audio = SliceAudio.load(slice);

  Float32List? decode(String src, int channels, int rate) {
    final key =
        '$cache/${src.hashCode.toRadixString(16)}_${channels}_$rate.f32';
    if (!File(key).existsSync()) {
      final r = Process.runSync('ffmpeg', [
        '-v', 'error', '-y', '-i', ffmpegInput(src) ?? src, '-f', 'f32le', //
        // ffmpeg's -ac 4 remixes quad to 4.0 (FL FR FC BC); quad stays.
        if (channels <= 2) ...['-ac', '$channels'], '-ar', '$rate', key,
      ]);
      if (r.exitCode != 0) {
        stderr.writeln('ffmpeg $src: ${r.stderr}');
        return null;
      }
    }
    final b = File(key).readAsBytesSync();
    return b.buffer.asFloat32List(b.offsetInBytes, b.lengthInBytes ~/ 4);
  }

  PcmSource? load(WaveformDef w) {
    final path = w.path;
    if (path == null) return null;
    final f = decode(path, w.channels, w.rate);
    return f == null
        ? null
        : MemoryPcmSource(f, channels: w.channels, sampleRate: w.rate);
  }

  PcmSource? voice(String file) {
    final src = sliceDiskPath(slice, 'audio/voice/$file');
    if (diskGameFile(src) == null) return null;
    final p = Process.runSync('ffprobe', [
      '-v', 'error', '-select_streams', 'a:0', '-show_entries', //
      'stream=channels,sample_rate', '-of', 'csv=p=0', ffmpegInput(src) ?? src,
    ]);
    final f = (p.stdout as String).trim().split(',');
    final rate = int.parse(f[0]), ch = int.parse(f[1]);
    final d = decode(src, ch, rate);
    return d == null
        ? null
        : MemoryPcmSource(d, channels: ch, sampleRate: rate);
  }

  final engine = fmodEngine(
    audio.banks,
    audio.mixer(log: stderr.writeln),
    load,
    voices: voice,
    log: stderr.writeln,
  );

  // The session, filtered: dropped events' later commands go too.
  final dropped = <int>{};
  final queue = <(int, AudioCommand)>[];
  for (final line in File(sessionPath).readAsLinesSync()) {
    if (line.isEmpty) continue;
    final j = jsonDecode(line) as Map<String, Object?>;
    final c = commandFromJson((j['c']! as Map).cast());
    if (c is StartEvent) {
      final keep =
          (solo == null || solo.hasMatch(c.path)) &&
          (mute == null || !mute.hasMatch(c.path));
      if (!keep) dropped.add(c.id);
    }
    if (dropped.contains(c.id) &&
        c is! StartMixState &&
        c is! SetMixStateParameter &&
        c is! StopMixState) {
      continue;
    }
    queue.add((j['f']! as int, c));
  }
  // Stable by frame (the session is in send order).
  final order = [for (var i = 0; i < queue.length; i++) i]
    ..sort((a, b) {
      final k = queue[a].$1.compareTo(queue[b].$1);
      return k != 0 ? k : a.compareTo(b);
    });
  final cmds = [for (final i in order) queue[i]];
  final first = cmds.first.$1;
  final last = cmds.last.$1 + 48000 * 2;
  final from = _opt(args, 'from') == null
      ? first
      : (double.parse(_opt(args, 'from')!) * 48000).round();
  final until = _opt(args, 'until') == null
      ? last
      : (double.parse(_opt(args, 'until')!) * 48000).round();
  engine.position = first;
  final wav = _opt(args, 'wav')?.let(WavWriter.new);
  if (args.contains('--master')) {
    for (final (f, c) in cmds) {
      engine.schedule(c, at: f);
    }
    final m = _Meter();
    while (engine.position < until) {
      final measure = engine.position >= from;
      final out = engine.render(math.min(1024, until - engine.position));
      if (measure) {
        m.add(out);
        wav?.add(out);
      }
    }
    wav?.close();
    stdout.writeln('master: rms ${_db(m.sum, m.n)} dBFS, peak ${_pk(m.peak)}');
    return;
  }
  final player = engine.player, mixer = engine.mixer;
  final busNames = {
    for (final MapEntry(:key, :value) in audio.names.entries)
      if (value.startsWith('bus:/') || value.startsWith('vca:/')) key: value,
  };

  final master = _Meter();
  final perEvent = <String, _Meter>{};
  final perBus = <String, _Meter>{};
  var win = _Meter();
  var winStart = from;
  final starts = <String, int>{};
  var next = 0;
  final idPath = <int, String>{};
  stdout.writeln('window  master-rms  peak');
  while (engine.position < until) {
    while (next < cmds.length && cmds[next].$1 <= engine.position) {
      final c = cmds[next++].$2;
      if (c is StartEvent) {
        idPath[c.id] = c.path;
        if (engine.position >= from) {
          starts[c.path] = (starts[c.path] ?? 0) + 1;
        }
      }
      engine.apply(c);
    }
    var n = 1024;
    if (next < cmds.length) n = math.min(n, cmds[next].$1 - engine.position);
    n = math.min(n, until - engine.position);
    if (n <= 0) n = 1;
    final measure = engine.position >= from;
    // EventPlayer.render with each instance metered on its own buffer.
    final inputs = <String, Float32List>{};
    for (final i in [...player.instances]) {
      final own = Float32List(n * 2);
      i.render(own, n);
      if (measure) {
        perEvent.putIfAbsent(i.def.path ?? '?', _Meter.new).add(own);
      }
      final buf = inputs.putIfAbsent(i.outputPath, () => Float32List(n * 2));
      for (var k = 0; k < own.length; k++) {
        buf[k] += own[k];
      }
      for (final MapEntry(:key, :value) in i.sendOutputs.entries) {
        if (measure) {
          perEvent.putIfAbsent('${i.def.path} -> $key', _Meter.new).add(value);
        }
        final o = inputs.putIfAbsent(key, () => Float32List(n * 2));
        for (var k = 0; k < value.length; k++) {
          o[k] += value[k];
        }
      }
      if (i.isDone) player.instances.remove(i);
    }
    final out = mixer.render(inputs, n);
    if (measure) {
      for (final b in mixer.buses) {
        final name = busNames[b.def.guid] ?? b.def.guid;
        perBus.putIfAbsent(name, _Meter.new).add(b.output, 0, n * 2);
      }
      master.add(out, 0, n * 2);
      win.add(out, 0, n * 2);
      wav?.add(Float32List.sublistView(out, 0, n * 2));
    }
    engine.position += n;
    if (measure && engine.position - winStart >= window * 48000) {
      stdout.writeln(
        '${(winStart / 48000).toStringAsFixed(1).padLeft(7)} '
        '${_db(win.sum, win.n)} ${_pk(win.peak)}',
      );
      win = _Meter();
      winStart = engine.position;
    }
    if (!measure) winStart = engine.position;
  }
  wav?.close();
  stdout.writeln(
    'master: rms ${_db(master.sum, master.n)} dBFS, '
    'peak ${_pk(master.peak)} dBFS',
  );
  stdout.writeln('\nbuses (rms over the whole stretch, peak):');
  final bl = perBus.entries.where((e) => e.value.peak > 0).toList()
    ..sort((a, b) => b.value.sum.compareTo(a.value.sum));
  for (final e in bl.take(top)) {
    stdout.writeln(
      '${_db(e.value.sum, e.value.n)} ${_pk(e.value.peak)}  ${e.key}',
    );
  }
  stdout.writeln('\nevents (own output, rms over the stretch, peak, starts):');
  final el = perEvent.entries.toList()
    ..sort((a, b) => b.value.sum.compareTo(a.value.sum));
  for (final e in el.take(top)) {
    stdout.writeln(
      '${_db(e.value.sum, master.n)} ${_pk(e.value.peak)} '
      '${(starts[e.key] ?? 0).toString().padLeft(4)}  ${e.key}',
    );
  }
  for (final p in engine.problems) {
    stderr.writeln('problem: $p');
  }
}

extension<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
