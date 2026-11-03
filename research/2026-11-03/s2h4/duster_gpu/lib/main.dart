// duster_gpu: runs packages/mcsm_enlighten/shaders' duster program on Flutter
// GPU's compute (the mcsm9 engine) over the inputs rdc_duster.py dumped from
// the S2 oracle, reads the visibility words back and compares them with the
// exe's. Prints DUSTER lines and exits; run.sh builds and runs it.
//
//   DGPU_IN=<dump dir> DGPU_EIDS=<events> [DGPU_OUT=<dir>] duster_gpu
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';
import 'package:flutter_gpu/gpu.dart' as gpu;

final _env = Platform.environment;
final _log = <String>[];

void say(String line) {
  stdout.writeln(line);
  _log.add(line);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
  var code = 1;
  try {
    code = await _run();
  } catch (e, st) {
    say('DUSTER error $e\n$st');
  }
  say('DUSTER done $code');
  final out = _env['DGPU_OUT'];
  if (out != null) File('$out/duster_gpu.txt').writeAsStringSync('${_log.join('\n')}\n');
  await stdout.flush().timeout(const Duration(seconds: 2), onTimeout: () {});
  exit(code);
}

Future<int> _run() async {
  final dir = _env['DGPU_IN']!;
  final ctx = gpu.gpuContext;
  final bundle = await rootBundle.load('dgpu_generated/duster.shaderbundle');
  final lib = (await gpu.ShaderLibrary.fromBytes(bundle))!;
  final point = lib['EnlightenDustersPoint']!;
  final pipeline = ctx.createComputePipeline(point);
  final readV = lib['ReadbackQuadVertex']!;
  final readF = lib['ReadbackWordsFragment']!;
  final readPipeline = ctx.createRenderPipeline(readV, readF);
  final quad = _view(ctx, Float32List.fromList([-1, -1, 1, -1, 1, 1, -1, -1, 1, 1, -1, 1]).buffer.asByteData());
  var ok = true;
  final textures = <String, gpu.Texture>{};
  for (final eid in _env['DGPU_EIDS']!.split(',')) {
    final d = jsonDecode(File('$dir/d$eid.json').readAsStringSync()) as Map<String, dynamic>;
    ByteData cb(int i) => _bytes('$dir/${d['cbuffers'][i]['file']}');
    final c0 = cb(1), c1 = cb(2), c2 = cb(3), c3 = cb(4);
    final n = c0.getUint32(41 * 16, Endian.little);
    final layer = c2.getUint32(37 * 16, Endian.little);
    final words = (n + 31) ~/ 32;
    // DusterParams (std140, all vec4 rows): world[3], face[16], spot_dir,
    // light_pos, atlas, range, cone, moments, counts.
    final p = ByteData(26 * 16);
    void row(int to, ByteData from, int r) {
      for (var k = 0; k < 16; k++) {
        p.setUint8(to * 16 + k, from.getUint8(r * 16 + k));
      }
    }

    for (var r = 0; r < 3; r++) {
      row(r, c1, r);
    }
    for (var r = 0; r < 16; r++) {
      row(3 + r, c2, 4 + r);
    }
    row(19, c2, 0);
    row(20, c2, 1);
    row(21, c2, 24);
    row(22, c2, 33);
    row(23, c2, 36);
    p.setFloat32(24 * 16, c3.getFloat32(3 * 16 + 8, Endian.little), Endian.little);
    p.setFloat32(24 * 16 + 4, c3.getFloat32(4 * 16, Endian.little), Endian.little);
    p.setFloat32(24 * 16 + 8, c3.getFloat32(4 * 16 + 4, Endian.little), Endian.little);
    p.setUint32(25 * 16, layer, Endian.little);
    p.setUint32(25 * 16 + 4, n, Endian.little);

    final ro0 = d['ro'][0] as Map<String, dynamic>;
    final tex = textures.putIfAbsent(ro0['id'] as String, () {
      final t = ctx.createTexture(
        gpu.StorageMode.hostVisible,
        ro0['w'] as int,
        ro0['h'] as int,
        format: gpu.PixelFormat.r16g16b16a16UNormInt,
        textureType: gpu.TextureType.texture2DArray,
        layers: ro0['layers'] as int,
        mipLevelCount: ro0['mips'] as int,
        enableRenderTargetUsage: false,
      );
      final files = (ro0['files'] as List).cast<String>();
      for (var l = 0; l < files.length; l++) {
        t.overwrite(_bytes('$dir/${files[l]}'), mipLevel: ro0['mip'] as int, slice: l);
      }
      return t;
    });
    final pts = _bytes('$dir/${d['ro'][1]['file']}');
    final points = _view(ctx, ByteData.sublistView(pts, 0, n * 32));
    final vis = _view(ctx, ByteData(words * 4));
    final params = _view(ctx, p);
    final sampler = gpu.SamplerOptions(
      minFilter: gpu.MinMagFilter.linear,
      magFilter: gpu.MinMagFilter.linear,
      mipFilter: gpu.MipFilter.nearest,
    );
    final times = <int>[];
    for (var rep = 0; rep < 21; rep++) {
      final cmd = ctx.createCommandBuffer();
      cmd.createComputePass()
        ..bindPipeline(pipeline)
        ..bindUniform(point.getUniformSlot('DusterParams'), params)
        ..bindStorageBuffer(point.getStorageBufferSlot('Points'), points)
        ..bindStorageBuffer(point.getStorageBufferSlot('Visibility'), vis)
        ..bindTexture(point.getUniformSlot('moment_map'), tex, sampler: sampler)
        ..dispatch(words);
      final sw = Stopwatch()..start();
      if (!await _done(cmd)) throw StateError('compute failed');
      times.add(sw.elapsedMicroseconds);
    }
    times.sort();
    final got = await _readWords(ctx, readPipeline, readF, quad, vis, words);
    final exe = _bytes('$dir/${d['rw'][0]['file']}');
    var differ = 0, visible = 0, ours = 0;
    for (var i = 0; i < words; i++) {
      final a = exe.getUint32(i * 4, Endian.little);
      differ += _bits(a ^ got[i]);
      visible += _bits(a);
      ours += _bits(got[i]);
    }
    final out = _env['DGPU_OUT'];
    if (out != null) {
      final b = ByteData(words * 4);
      for (var i = 0; i < words; i++) {
        b.setUint32(i * 4, got[i], Endian.little);
      }
      File('$out/v$eid.bin').writeAsBytesSync(b.buffer.asUint8List());
    }
    say('DUSTER eid $eid points $n layer $layer visible exe $visible ours $ours '
        'bits differing $differ (${(100 * differ / n).toStringAsFixed(2)}%) '
        'submit-to-done median ${times[times.length ~/ 2]} us min ${times.first} us');
    if (differ > n ~/ 100) ok = false;
  }
  return ok ? 0 : 1;
}

/// The visibility words through readback_words.frag: one byte per pixel.
Future<List<int>> _readWords(
  gpu.GpuContext ctx,
  gpu.RenderPipeline pipeline,
  gpu.Shader f,
  gpu.BufferView quad,
  gpu.BufferView words,
  int count,
) async {
  final h = (count * 4 + 63) ~/ 64;
  final target = ctx.createTexture(gpu.StorageMode.devicePrivate, 64, h);
  final cmd = ctx.createCommandBuffer();
  final countView = _view(ctx, Uint32List.fromList([count, 0, 0, 0]).buffer.asByteData());
  cmd.createRenderPass(gpu.RenderTarget.singleColor(gpu.ColorAttachment(texture: target)))
    ..bindPipeline(pipeline)
    ..bindVertexBuffer(quad)
    ..bindStorageBuffer(f.getStorageBufferSlot('Words'), words)
    ..bindUniform(f.getUniformSlot('Count'), countView)
    ..draw(6);
  if (!await _done(cmd)) throw StateError('readback failed');
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawImage(target.asImage(), ui.Offset.zero, ui.Paint());
  final picture = recorder.endRecording();
  final image = await picture.toImage(64, h);
  picture.dispose();
  final px = (await image.toByteData())!;
  image.dispose();
  return [
    for (var i = 0; i < count; i++)
      px.getUint8((4 * i) * 4) |
          px.getUint8((4 * i + 1) * 4) << 8 |
          px.getUint8((4 * i + 2) * 4) << 16 |
          px.getUint8((4 * i + 3) * 4) << 24,
  ];
}

Future<bool> _done(gpu.CommandBuffer cb) {
  final c = Completer<bool>();
  cb.submit(completionCallback: c.complete);
  return c.future;
}

gpu.BufferView _view(gpu.GpuContext ctx, ByteData data) {
  final b = ctx.createDeviceBufferWithCopy(data);
  return gpu.BufferView(b, offsetInBytes: 0, lengthInBytes: data.lengthInBytes);
}

ByteData _bytes(String path) => File(path).readAsBytesSync().buffer.asByteData();

int _bits(int v) {
  var c = 0;
  for (var x = v; x != 0; x &= x - 1) {
    c++;
  }
  return c;
}
