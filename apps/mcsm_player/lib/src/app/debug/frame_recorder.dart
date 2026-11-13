// The frame recorder (F6 / the panel's "Record frames"): the next ~2 s of
// real-time frames as PNGs plus, per frame, what the look fed each visible
// object — to catch a frame-to-frame flicker the moment it happens.
// Nothing runs while it isn't recording.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_scene/scene.dart';
// flutter_gpu itself: the copy (flutter_scene's shim re-exports it on
// native, but its analyzer stub has no texture-to-texture copy).
import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:vector_math/vector_math.dart';

/// A number rounded to 5 decimals for the log (flips are large; noise isn't
/// worth the bytes).
double r5(double x) => x.isFinite ? (x * 1e5).roundToDouble() / 1e5 : x;
List<double> v5(Iterable<double> v) => [for (final x in v) r5(x)];

/// A light agent as the frame's look saw it (Telltale frame).
Map<String, Object?> lightRecord(TtLight l) => {
  'name': l.name,
  'type': l.type,
  'on': l.on,
  'groups': (l.groups.toList()..sort()),
  'color': v5(l.color.storage),
  'final': v5(l.finalColor.storage),
  'intensity': r5(l.intensity),
  'dimmer': r5(l.dimmer),
  'diffuse': r5(l.diffuseIntensity),
  'pos': v5(l.position.storage),
  'dir': v5(l.direction.storage),
};

/// Whether a Telltale-frame sphere is in [viewProjection]'s frustum
/// (flutter_scene's world is the Telltale frame mirrored in z).
bool sphereInView(Vector3 center, double radius, Matrix4? viewProjection) {
  if (viewProjection == null) return true;
  final f = Frustum.matrix(viewProjection);
  return f.intersectsWithSphere(
    Sphere.centerRadius(Vector3(center.x, center.y, -center.z), radius),
  );
}

/// The recorder's state: off, or writing `frames/<n>/` under a run.
class FrameRecorder {
  FrameRecorder({
    this.seconds = 2,
    this.maxWidth = 1280,
    this.maxImages = 240,
    this.log,
  });

  /// How long a recording lasts by default (wall clock).
  final double seconds;

  /// The PNGs are half the presented image, at most [maxWidth] wide; at
  /// most [maxImages] are kept per recording (later frames log only).
  final int maxWidth, maxImages;
  double _seconds = 2;
  final void Function(String)? log;

  Directory? _dir;
  IOSink? _jsonl;
  final _clock = Stopwatch();
  int _n = 0;

  /// This tick's record, waiting for its paint (or the next tick).
  Map<String, Object?>? _pending;

  /// Frames copied off the GPU, waiting to be scaled.
  final _images = <(String, gpu.Texture)>[];

  /// Scaled frames waiting for a PNG encoder (GPU images: the Dart heap
  /// holds one frame per running encoder only).
  final _queue = <(String, ui.Image)>[];
  int _encoders = 0;
  Completer<void>? _idle;

  /// Whether a recording is running.
  bool get recording => _dir != null;

  /// The folder of the last recording started.
  String? lastDir;

  /// Frames written by the last recording, and whether its PNGs are done.
  int frames = 0;
  bool writing = false;

  /// Starts a recording under `<runDir>/frames/<n>/` (no-op while one runs).
  Directory? start(Directory runDir, {double? seconds}) {
    if (recording) return null;
    _seconds = seconds ?? this.seconds;
    final root = Directory('${runDir.path}/frames')
      ..createSync(recursive: true);
    var k = 0;
    while (Directory('${root.path}/$k').existsSync()) {
      k++;
    }
    final d = Directory('${root.path}/$k')..createSync();
    _dir = d;
    lastDir = d.path;
    _jsonl = File('${d.path}/frames.jsonl').openWrite();
    _n = 0;
    frames = 0;
    writing = true;
    _clock
      ..reset()
      ..start();
    log?.call('frame recorder: ${d.path}');
    return d;
  }

  /// One applied game frame: [record] is built only while recording.
  void tick(Map<String, Object?> Function() record) {
    if (_dir == null) return;
    _flushPending();
    if (_clock.elapsedMicroseconds > _seconds * 1e6) {
      stop();
      return;
    }
    _pending = {'n': _n++, ...record()};
  }

  /// After the frame painted: its image (a GPU copy of the renderer's back
  /// buffer, [source]).
  void painted(Scene scene, {required bool paced, Object? source}) {
    final p = _pending;
    if (_dir == null || p == null) return;
    final stem = (p['n'] as int).toString().padLeft(4, '0');
    final name = '$stem.png';
    final src = source as gpu.Texture?;
    if (src != null && _images.length + _queue.length >= maxImages) {
      p['pngDropped'] = true;
    } else if (src != null) {
      _copy(src, name);
      p['png'] = name;
    }
    p['painted'] = true;
    if (paced) p['paced'] = true;
    _flushPending();
    _drain();
  }

  /// A GPU copy of [src] (on native the shim's Texture is flutter_gpu's),
  /// encoded later as [name].
  void _copy(gpu.Texture src, String name) {
    final dst = gpu.gpuContext.createTexture(
      gpu.StorageMode.devicePrivate,
      src.width,
      src.height,
      format: src.format,
      enableShaderReadUsage: true,
      enableRenderTargetUsage: true,
    );
    gpu.gpuContext.createCommandBuffer()
      ..copyTextureToTexture(
        gpu.TextureRegion(src),
        gpu.TextureDestinationRegion(dst),
      )
      ..submit();
    _images.add((name, dst));
  }

  void _flushPending() {
    final p = _pending;
    if (p == null) return;
    _pending = null;
    _jsonl?.writeln(jsonEncode(p));
    frames++;
  }

  /// Ends the recording (it ends by itself after [seconds]); completes when
  /// its files are written.
  Future<void> stop() {
    if (_dir == null) return _written();
    _flushPending();
    final d = _dir!;
    _dir = null;
    _clock.stop();
    final sink = _jsonl;
    _jsonl = null;
    _drain();
    _pump();
    final n = frames;
    return Future.wait([?sink?.close(), _written()]).whenComplete(() {
      writing = false;
      log?.call('frame recorder: $n frames in ${d.path}');
    });
  }

  /// Scales the copied frames on the GPU and queues them for the encoders.
  void _drain() {
    final dir = _dir?.path ?? lastDir;
    if (dir == null) return;
    for (final (name, tex) in _images) {
      final full = tex.asImage();
      final scale = math.min(0.5, maxWidth / full.width);
      final w = (full.width * scale).round(), h = (full.height * scale).round();
      final rec = ui.PictureRecorder();
      ui.Canvas(rec).drawImageRect(
        full,
        ui.Rect.fromLTWH(0, 0, full.width.toDouble(), full.height.toDouble()),
        ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        ui.Paint()..filterQuality = ui.FilterQuality.medium,
      );
      final picture = rec.endRecording();
      _queue.add(('$dir/$name', picture.toImageSync(w, h)));
      picture.dispose();
      full.dispose();
    }
    _images.clear();
  }

  /// After the recording (so the recorded frames keep their timing): two
  /// encoders at a time, each a read-back and an isolate's PNG encode.
  void _pump() {
    while (!recording && _encoders < 2 && _queue.isNotEmpty) {
      final (path, image) = _queue.removeAt(0);
      _encoders++;
      () async {
        try {
          // A UI layer keeps its alpha (straight, as PNG wants it), so a
          // viewer can lay it over its 3D frame; the 3D frame is opaque.
          final layer = _isLayer(path);
          final raw = await image.toByteData(
            format: layer
                ? ui.ImageByteFormat.rawStraightRgba
                : ui.ImageByteFormat.rawRgba,
          );
          final (w, h) = (image.width, image.height);
          image.dispose();
          if (raw == null) return;
          final bytes = TransferableTypedData.fromList([
            raw.buffer.asUint8List(),
          ]);
          await _writePng(path, bytes, w, h, alpha: layer);
        } finally {
          _encoders--;
          _pump();
          if (_encoders == 0 && _queue.isEmpty) {
            _idle?.complete();
            _idle = null;
          }
        }
      }();
    }
  }

  Future<void> _written() {
    if (_encoders == 0 && _queue.isEmpty) return Future.value();
    return (_idle ??= Completer<void>()).future;
  }
}

/// Encodes and writes one frame on a worker isolate (its own function: a
/// closure would carry the caller's context, ui.Image included, to the
/// isolate).
Future<void> _writePng(
  String path,
  TransferableTypedData bytes,
  int w,
  int h, {
  bool alpha = false,
}) => Isolate.run(() {
  final rgba = bytes.materialize().asUint8List();
  File(path).writeAsBytesSync(encodePng(rgba, w, h, alpha: alpha));
});

/// Whether [path] is a UI layer's image (`NNNN.<tag>.png`).
bool _isLayer(String path) => RegExp(r'\d{4}\.[^/.]+\.png$').hasMatch(path);

/// [rgba] (8-bit RGBA rows, top first) as a PNG: unfiltered rows, zlib
/// level 1 (fast). RGB unless [alpha] (then RGBA, straight alpha).
Uint8List encodePng(
  Uint8List rgba,
  int width,
  int height, {
  bool alpha = false,
}) {
  final channels = alpha ? 4 : 3;
  final rows = Uint8List((width * channels + 1) * height);
  var o = 0, i = 0;
  for (var y = 0; y < height; y++) {
    rows[o++] = 0;
    for (var x = 0; x < width; x++) {
      rows[o++] = rgba[i];
      rows[o++] = rgba[i + 1];
      rows[o++] = rgba[i + 2];
      if (alpha) rows[o++] = rgba[i + 3];
      i += 4;
    }
  }
  final out = BytesBuilder(copy: false)
    ..add(const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  void chunk(String type, List<int> data) {
    final head = ByteData(8)..setUint32(0, data.length);
    for (var k = 0; k < 4; k++) {
      head.setUint8(4 + k, type.codeUnitAt(k));
    }
    final t = head.buffer.asUint8List(4, 4);
    final crc = ByteData(4)..setUint32(0, _crc32([t, data]));
    out
      ..add(head.buffer.asUint8List())
      ..add(data)
      ..add(crc.buffer.asUint8List());
  }

  chunk(
    'IHDR',
    (ByteData(13)
          ..setUint32(0, width)
          ..setUint32(4, height)
          ..setUint8(8, 8) // bit depth
          ..setUint8(9, alpha ? 6 : 2)) // RGBA or RGB
        .buffer
        .asUint8List(),
  );
  chunk('IDAT', ZLibEncoder(level: 1).convert(rows));
  chunk('IEND', const []);
  return out.takeBytes();
}

final _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = c & 1 != 0 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
  }
  return c;
});

int _crc32(List<List<int>> parts) {
  var c = 0xffffffff;
  for (final p in parts) {
    for (final b in p) {
      c = _crcTable[(c ^ b) & 0xff] ^ (c >>> 8);
    }
  }
  return c ^ 0xffffffff;
}

/// The record of one applied frame: time, dt and camera.
Map<String, Object?> frameRecord({
  required double t,
  required int frame,
  required double dt,
  required double wall,
  required bool presented,
  String? cameraAgent,
  Camera? camera,
}) => {
  'frame': frame,
  't': r5(t),
  'dt': r5(dt),
  'wall': r5(wall),
  'presented': presented,
  'camera': {
    'agent': cameraAgent,
    if (camera != null) ...{
      'eye': v5(camera.position.storage),
      'forward': v5(camera.forward.storage),
      'up': v5(camera.up.storage),
      if (camera.projection case final PerspectiveProjection p) ...{
        'fovY': r5(p.fovRadiansY * radians2Degrees),
        'near': r5(p.near),
        'far': r5(p.far),
      },
    },
  },
};
