import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:mcsm_audio/mcsm_audio.dart';

import 'samples.dart';

/// An [AudioEngine] for a slice on its own isolate: commands go in (with the
/// frame they apply at), rendered blocks come back.
class RenderIsolate {
  RenderIsolate._(this._isolate, this._send, this._blocks, this._problems);

  static Future<RenderIsolate> spawn(String slice, {int seed = 0}) async {
    final reply = ReceivePort();
    final isolate = await Isolate.spawn(_main, (slice, seed, reply.sendPort));
    final blocks = StreamController<Float32List>();
    final problems = StreamController<String>.broadcast();
    final ready = Completer<SendPort>();
    reply.listen((m) {
      switch (m) {
        case ('ready', final SendPort p):
          ready.complete(p);
        case ('block', final TransferableTypedData t):
          blocks.add(t.materialize().asFloat32List());
        case ('problem', final String s):
          problems.add(s);
      }
    });
    return RenderIsolate._(isolate, await ready.future, blocks, problems);
  }

  final Isolate _isolate;
  final SendPort _send;
  final StreamController<Float32List> _blocks;
  final StreamController<String> _problems;

  /// Rendered blocks, in request order.
  Stream<Float32List> get blocks => _blocks.stream;
  Stream<String> get problems => _problems.stream;

  /// Applies [c] at frame [at] (at the render head when null or past).
  void command(AudioCommand c, {int? at}) => _send.send(('cmd', c, at));

  /// Asks for the next [frames] frames.
  void render(int frames) => _send.send(('render', frames));

  void dispose() {
    _send.send(('stop',));
    _isolate.kill(priority: Isolate.beforeNextEvent);
    _blocks.close();
    _problems.close();
  }

  static void _main((String, int, SendPort) args) {
    final (slice, seed, reply) = args;
    final audio = SliceAudio.load(slice);
    final samples = SliceSamples(slice);
    final seen = <String>{};
    final engine = AudioEngine(
      audio.banks,
      audio.mixer(),
      samples.waveform,
      voices: samples.voice,
      seed: seed,
    );
    final port = ReceivePort();
    reply.send(('ready', port.sendPort));
    port.listen((m) {
      switch (m) {
        case ('cmd', final AudioCommand c, final int? at):
          at == null ? engine.apply(c) : engine.schedule(c, at: at);
        case ('render', final int frames):
          final b = engine.render(frames);
          reply.send(('block', TransferableTypedData.fromList([b])));
          for (final p in engine.problems) {
            if (seen.add(p)) reply.send(('problem', p));
          }
        case ('stop',):
          port.close();
      }
    });
  }
}
