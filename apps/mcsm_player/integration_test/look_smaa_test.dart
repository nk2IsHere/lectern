import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_scene/scene.dart';
// The shader library loader (0.24.3 is pinned).
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mcsm_look/mcsm_look.dart' show readRgbaPng;
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

bool gpuAvailable() {
  try {
    Scene();
    return true;
  } catch (_) {
    return false;
  }
}

/// S1's SMAA (TtSmaa, docs/formats/visual.md "Anti-aliasing") on fixed
/// images, in the macOS app:
/// `flutter test integration_test/look_smaa_test.dart -d macos`, with the
/// slice whose textures/ holds the SMAA lookups in `--dart-define=
/// SMAA_SLICE=<dir>` (default the ep101 slice). `SMAA_IN=<png,…>` and
/// `SMAA_OUT=<png,…>` also run it on RGBA PNGs (oracle frames drawn with
/// the game's AA off) for comparison with the game's own SMAA frames.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (!gpuAvailable()) {
    test('SMAA tests need a GPU', () => markTestSkipped('no GPU context'));
    return;
  }
  const sliceArg = String.fromEnvironment('SMAA_SLICE');
  final slice = sliceArg.isEmpty
      ? mcsmPath('converted/s1/slices/ep101')
      : sliceArg;
  if (!File('$slice/textures/smaa_area_lookup.png').existsSync()) {
    test('SMAA tests need the lookups', () => markTestSkipped(slice));
    return;
  }

  late TtSmaa smaa;
  setUpAll(() async {
    await Scene.initializeStaticResources();
    smaa = (await TtSmaa.load(slice))!;
  });

  Future<Uint8List> run(
    WidgetTester tester,
    Uint8List rgba,
    int w,
    int h,
  ) async {
    final out = await tester.runAsync(() async {
      final input = gpu.gpuContext.createTexture(
        gpu.StorageMode.hostVisible,
        w,
        h,
        format: gpu.PixelFormat.r8g8b8a8UNormInt,
      );
      input.overwrite(ByteData.sublistView(rgba));
      final target = gpu.gpuContext.createTexture(
        gpu.StorageMode.devicePrivate,
        w,
        h,
        format: gpu.PixelFormat.r8g8b8a8UNormInt,
        enableRenderTargetUsage: true,
        enableShaderReadUsage: true,
      );
      smaa.runOn(input, target);
      final image = target.asImage();
      final b = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      return Uint8List.sublistView(b);
    });
    return out!;
  }

  testWidgets('a flat image passes unchanged; a hard slope blends', (
    tester,
  ) async {
    const w = 64, h = 64;
    final flat = Uint8List(w * h * 4);
    for (var i = 0; i < w * h; i++) {
      flat.setAll(i * 4, [90, 120, 30, 255]);
    }
    final a = await run(tester, flat, w, h);
    for (var i = 0; i < w * h * 4; i += 4) {
      expect(a.sublist(i, i + 3), [90, 120, 30]);
    }
    // A shallow slope (1 in 4): SMAA's area lookup gives the steps' pixels
    // in-between values; the input has none.
    final edge = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final v = y * 4 < x + 64 ? 255 : 0;
        edge.setAll((y * w + x) * 4, [v, v, v, 255]);
      }
    }
    final on = await run(tester, edge, w, h);
    var between = 0;
    for (var i = 0; i < on.length; i += 4) {
      if (on[i] > 8 && on[i] < 247) between++;
    }
    expect(between, greaterThan(20));
  });

  // `--dart-define=SMAA_BENCH=true`: the chain's GPU time on a 1920 × 1080
  // frame of the oracle-like content in SMAA_IN (or the slope), 60 runs
  // waited for by one readback, against the readback alone.
  if (const bool.fromEnvironment('SMAA_BENCH')) {
    testWidgets('SMAA GPU time at 1920 × 1080', (tester) async {
      const w = 1920, h = 1080;
      final rgba = Uint8List(w * h * 4);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          // Steps and slopes everywhere: a dense worst case of edges.
          final v = ((x ~/ 7 + y ~/ 3) & 1) * 200 + 20;
          rgba.setAll((y * w + x) * 4, [v, v ~/ 2, 255 - v, 255]);
        }
      }
      await tester.runAsync(() async {
        final input = gpu.gpuContext.createTexture(
          gpu.StorageMode.hostVisible,
          w,
          h,
          format: gpu.PixelFormat.r8g8b8a8UNormInt,
        )..overwrite(ByteData.sublistView(rgba));
        final target = gpu.gpuContext.createTexture(
          gpu.StorageMode.devicePrivate,
          w,
          h,
          format: gpu.PixelFormat.r8g8b8a8UNormInt,
          enableRenderTargetUsage: true,
          enableShaderReadUsage: true,
        );
        Future<double> timed(int runs) async {
          final sw = Stopwatch()..start();
          for (var i = 0; i < runs; i++) {
            smaa.runOn(input, target);
          }
          await target.asImage().toByteData(format: ui.ImageByteFormat.rawRgba);
          return sw.elapsedMicroseconds / 1000;
        }

        await timed(3);
        final base = await timed(0), many = await timed(60);
        // ignore: avoid_print
        print(
          'SMAA bench: ${((many - base) / 60).toStringAsFixed(3)} ms '
          'per frame (60 runs ${many.toStringAsFixed(1)} ms, readback '
          '${base.toStringAsFixed(1)} ms)',
        );
      });
    });
  }

  const input = String.fromEnvironment('SMAA_IN');
  const output = String.fromEnvironment('SMAA_OUT');
  if (input.isNotEmpty && output.isNotEmpty) {
    testWidgets('SMAA on $input → $output', (tester) async {
      final ins = input.split(','), outs = output.split(',');
      for (var i = 0; i < ins.length; i++) {
        final img = readRgbaPng(File(ins[i]).readAsBytesSync());
        final out = await run(tester, img.rgba, img.width, img.height);
        File(outs[i]).writeAsBytesSync(_png(img.width, img.height, out));
      }
    });
  }
}

/// RGBA8 → PNG (filter 0, stored by zlib).
Uint8List _png(int w, int h, Uint8List rgba) {
  final raw = BytesBuilder();
  for (var y = 0; y < h; y++) {
    raw
      ..addByte(0)
      ..add(Uint8List.sublistView(rgba, y * w * 4, (y + 1) * w * 4));
  }
  final out = BytesBuilder()..add([137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String type, List<int> data) {
    final body = [...type.codeUnits, ...data];
    out
      ..add(Uint8List(4)..buffer.asByteData().setUint32(0, data.length))
      ..add(body)
      ..add(Uint8List(4)..buffer.asByteData().setUint32(0, _crc(body)));
  }

  chunk(
    'IHDR',
    (ByteData(13)
          ..setUint32(0, w)
          ..setUint32(4, h)
          ..setUint8(8, 8)
          ..setUint8(9, 6))
        .buffer
        .asUint8List(),
  );
  chunk('IDAT', ZLibEncoder().convert(raw.takeBytes()));
  chunk('IEND', const []);
  return out.takeBytes();
}

int _crc(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c ^= b;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
    }
  }
  return c ^ 0xFFFFFFFF;
}
