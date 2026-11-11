/// Renders one event of a slice through the whole mixer to a WAV, for
/// comparing with the oracle's render of the same event (the game's FMOD
/// 1.06 under CrossOver).
/// Dev only: waveforms are decoded with ffmpeg into [--cache].
///
/// usage: `dart run tool/render_event.dart slice out.wav seconds event`
/// `[--param=name=value]... [--at=seconds:name=value]... [--stop-at=seconds]`
/// `[--seed=n] [--cache=dir] [--snap=path] [--spatial=seconds:azimuth:distance]...`
/// `[--also=event]...` (started first: a mix event)
/// `[--voice=file]` (the programmer sound: an audio file, decoded with ffmpeg)
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart';

String? _opt(List<String> args, String name) => args
    .where((a) => a.startsWith('--$name='))
    .map((a) => a.substring(name.length + 3))
    .firstOrNull;

void main(List<String> args) {
  final pos = args.where((a) => !a.startsWith('--')).toList();
  final slice = pos[0], out = pos[1], seconds = double.parse(pos[2]);
  final path = pos[3];
  final cache =
      _opt(args, 'cache') ?? '${Directory.systemTemp.path}/mcsm-pcm-cache';
  Directory(cache).createSync(recursive: true);
  final audio = SliceAudio.load(slice);
  PcmSource? decode(String src, int channels, int rate) {
    final key = '$cache/${src.hashCode.toRadixString(16)}_$channels.f32';
    if (!File(key).existsSync()) {
      final r = Process.runSync('ffmpeg', [
        '-v', 'error', '-y', '-i', src, '-f', 'f32le', //
        // ffmpeg's -ac 4 remixes quad to 4.0 (FL FR FC BC); quad stays.
        if (channels <= 2) ...['-ac', '$channels'], '-ar', '$rate', key,
      ]);
      if (r.exitCode != 0) {
        stderr.writeln('ffmpeg $src: ${r.stderr}');
        return null;
      }
    }
    final b = File(key).readAsBytesSync();
    return MemoryPcmSource(
      b.buffer.asFloat32List(b.offsetInBytes, b.lengthInBytes ~/ 4),
      channels: channels,
      sampleRate: rate,
    );
  }

  PcmSource? load(EventBank bank, WaveformDef w) {
    if (w.file == null || bank.dir == null) return null;
    final src = '${bank.dir}/${w.file}';
    final key =
        '$cache/${'${bank.name}_${w.file}'.hashCode.toRadixString(16)}'
        '_${w.channels}.f32';
    if (!File(key).existsSync()) {
      final r = Process.runSync('ffmpeg', [
        '-v', 'error', '-y', '-i', src, '-f', 'f32le', //
        // ffmpeg's -ac 4 remixes quad to 4.0 (FL FR FC BC); quad stays.
        if (w.channels <= 2) ...['-ac', '${w.channels}'],
        '-ar',
        '${w.rate}',
        key,
      ]);
      if (r.exitCode != 0) {
        stderr.writeln('ffmpeg $src: ${r.stderr}');
        return null;
      }
    }
    final b = File(key).readAsBytesSync();
    return MemoryPcmSource(
      b.buffer.asFloat32List(b.offsetInBytes, b.lengthInBytes ~/ 4),
      channels: w.channels,
      sampleRate: w.rate,
    );
  }

  final engine = AudioEngine(
    audio.banks,
    audio.mixer(log: stderr.writeln),
    load,
    voices: (f) => decode(f, 1, 44100),
    seed: int.parse(_opt(args, 'seed') ?? '0'),
    log: stderr.writeln,
  );
  var id = 1;
  for (final s in args.where((a) => a.startsWith('--snap='))) {
    engine.apply(StartSnapshot(id++, s.substring(7)));
  }
  for (final a in args.where((a) => a.startsWith('--also='))) {
    engine.apply(StartEvent(id++, a.substring(7)));
  }
  engine.apply(StartEvent(0, path, voice: _opt(args, 'voice')));
  for (final p in args.where((a) => a.startsWith('--param='))) {
    final kv = p.substring(8).split('=');
    engine.apply(SetParameter(0, kv[0], double.parse(kv[1])));
  }
  for (final a in args.where((a) => a.startsWith('--at='))) {
    final [at, assign] = a.substring(5).split(':');
    final kv = assign.split('=');
    engine.schedule(
      SetParameter(0, kv[0], double.parse(kv[1])),
      at: (double.parse(at) * 48000).round(),
    );
  }
  for (final a in args.where((a) => a.startsWith('--spatial='))) {
    final [at, az, d] = a.substring(10).split(':').map(double.parse).toList();
    engine.schedule(SetSpatial(0, az, d), at: (at * 48000).round());
  }
  if (_opt(args, 'stop-at') case final s?) {
    engine.schedule(const StopEvent(0), at: (double.parse(s) * 48000).round());
  }
  final w = WavWriter(out);
  final total = (seconds * 48000).round();
  for (var done = 0; done < total; done += 1024) {
    final Float32List b = engine.render(1024);
    w.add(b);
  }
  w.close();
  for (final p in engine.problems) {
    stderr.writeln('problem: $p');
  }
  stdout.writeln('rendered $path -> $out ($seconds s)');
}
