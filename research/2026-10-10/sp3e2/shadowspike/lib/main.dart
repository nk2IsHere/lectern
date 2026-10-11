// SP3e2 shadow spike: per-caster 1024² orthographic depth maps rendered each
// frame into one r32Float atlas strip with flutter_scene's own ShadowEncoder
// (skinned + cutout casters), between Scene.update and Scene.render, then
// sampled by a receiver .fmat (S1 effect-48 math, casters combined by max).
//
// Args: --out=<png> --frames=N --size=WxH --casters=N --jesse=<glb>
//       --mode=shadow|none --pcf --alternate --bench=N
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart' hide Animation, Matrix4;
import 'package:flutter_scene/scene.dart';
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/render_scene.dart' show RenderItem;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/shadow_encoder.dart' show ShadowEncoder;
// ignore: implementation_imports
import 'package:flutter_scene/src/render/frame_transients.dart'
    show uniformTransients, rendererSubmissions;
import 'package:vector_math/vector_math.dart';

// ignore: avoid_print
void log(String m) => print('spike: $m');

String arg(List<String> a, String k, String d) {
  for (final s in a) {
    if (s.startsWith('--$k=')) return s.substring(k.length + 3);
  }
  return d;
}

Future<void> main(List<String> argv) async {
  WidgetsFlutterBinding.ensureInitialized();
  runZonedGuarded(
    () async {
      try {
        await run(argv);
        exit(0);
      } catch (e, st) {
        log('error: $e\n$st');
        exit(1);
      }
    },
    (e, st) {
      log('error: $e\n$st');
      exit(1);
    },
  );
}

const tile = 1024;
const gutterScale = 1022 / 1024; // B = Scale(s, s, 1), no offset

class Caster {
  Caster(this.name, this.root);
  final String name;
  final Node root;
  final items = <RenderItem>[];
  final skins = <Skin>[];
  Matrix4 sample = Matrix4.zero();
  Matrix4 raster = Matrix4.zero();
}

bool under(Object? n, Node root) {
  var c = n is Node ? n : null;
  while (c != null) {
    if (identical(c, root)) return true;
    c = c.parent;
  }
  return false;
}

void collectSkins(Node n, List<Skin> out) {
  final s = n.skin;
  if (s != null && !out.contains(s)) out.add(s);
  for (final c in n.children) {
    collectSkins(c, out);
  }
}

/// §1a fit (light view from the caster's world AABB, pad, texel snap,
/// 1-texel gutter), in flutter_scene's light basis (right = up × dir).
void fit(Caster c, Vector3 dir, double bias) {
  final box = Aabb3();
  var first = true;
  for (final it in c.items) {
    final b = it.worldBounds;
    if (b == null) continue;
    if (first) {
      box.copyFrom(b);
      first = false;
    } else {
      box.hull(b);
    }
  }
  // Skinned items keep their baked local bounds; cover the live joints too.
  for (final s in c.skins) {
    for (final j in s.joints) {
      if (j == null) continue;
      final p = j.globalTransform.getTranslation();
      if (first) {
        box.min.setFrom(p);
        box.max.setFrom(p);
        first = false;
      }
      box.hullPoint(p - Vector3.all(0.3));
      box.hullPoint(p + Vector3.all(0.3));
    }
  }
  final corners = [
    for (var i = 0; i < 8; i++)
      Vector3(
        i & 1 == 0 ? box.min.x : box.max.x,
        i & 2 == 0 ? box.min.y : box.max.y,
        i & 4 == 0 ? box.min.z : box.max.z,
      ),
  ];
  final center = (box.min + box.max) * 0.5;
  final diag = (corners[0] - corners[7]).length;
  final f = dir.normalized();
  final eye = center - f * (0.7 * diag);
  final up0 = f.y.abs() > 0.99 ? Vector3(0, 0, 1) : Vector3(0, 1, 0);
  final r = up0.cross(f)..normalize();
  final u = f.cross(r)..normalize();
  final mn = Vector3.all(double.infinity), mx = Vector3.all(-double.infinity);
  for (final p in corners) {
    final d = p - eye;
    final v = Vector3(d.dot(r), d.dot(u), d.dot(f));
    mn.setValues(math.min(mn.x, v.x), math.min(mn.y, v.y), math.min(mn.z, v.z));
    mx.setValues(math.max(mx.x, v.x), math.max(mx.y, v.y), math.max(mx.z, v.z));
  }
  const n = 1022.0;
  for (var a = 0; a < 3; a++) {
    final pad = (mx[a] - mn[a]) / (2 * n);
    mn[a] -= pad;
    mx[a] += pad;
    final texel = (mx[a] - mn[a]) / n;
    mn[a] = (mn[a] / texel).floorToDouble() * texel;
    mx[a] = (mx[a] / texel).floorToDouble() * texel;
  }
  // Light view (rows r, u, f; eye at the origin).
  final view = Matrix4.zero()
    ..setRow(0, Vector4(r.x, r.y, r.z, -r.dot(eye)))
    ..setRow(1, Vector4(u.x, u.y, u.z, -u.dot(eye)))
    ..setRow(2, Vector4(f.x, f.y, f.z, -f.dot(eye)))
    ..setRow(3, Vector4(0, 0, 0, 1));
  final sx = 2 / (mx.x - mn.x), sy = 2 / (mx.y - mn.y), sz = 1 / (mx.z - mn.z);
  // Ortho NDC (x, y in [-1, 1], depth in [0, 1]).
  final ortho = Matrix4.zero()
    ..setRow(0, Vector4(sx, 0, 0, -1 - mn.x * sx))
    ..setRow(1, Vector4(0, sy, 0, -1 - mn.y * sy))
    ..setRow(2, Vector4(0, 0, sz, -mn.z * sz))
    ..setRow(3, Vector4(0, 0, 0, 1));
  const s = gutterScale;
  // Raster: NDC scaled into texels [0, 1022)² from the tile's top-left.
  final gut = Matrix4.zero()
    ..setRow(0, Vector4(s, 0, 0, s - 1))
    ..setRow(1, Vector4(0, s, 0, 1 - s))
    ..setRow(2, Vector4(0, 0, 1, 0))
    ..setRow(3, Vector4(0, 0, 0, 1));
  c.raster = gut * ortho * view;
  // Sample: u = s(0.5x + 0.5), v = s(0.5 - 0.5y) (top-down), z - bias'.
  final a = Matrix4.zero()
    ..setRow(0, Vector4(0.5 * s, 0, 0, 0.5 * s))
    ..setRow(1, Vector4(0, -0.5 * s, 0, 0.5 * s))
    ..setRow(2, Vector4(0, 0, 1, -math.max(bias * sz, 0.0)))
    ..setRow(3, Vector4(0, 0, 0, 1));
  c.sample = a * ortho * view;
}

Future<void> run(List<String> a) async {
  final out = arg(a, 'out', '/Volumes/mcsm-toolchain/research-sp3e2/out.png');
  final frames = int.parse(arg(a, 'frames', '6'));
  final size = arg(a, 'size', '1280x720').split('x').map(int.parse).toList();
  final casterCount = int.parse(arg(a, 'casters', '2'));
  final jessePath = arg(a, 'jesse', '');
  final mode = arg(a, 'mode', 'shadow');
  final pcf = a.contains('--pcf');
  final alternate = a.contains('--alternate');
  final bench = int.parse(arg(a, 'bench', '0'));
  final flat = a.contains('--flat');
  final recv = a.contains('--recv');
  final infoTex = a.contains('--infotex');

  await Scene.initializeStaticResources();
  await Scene.preload();
  final scene = Scene()
    ..toneMapping = ToneMappingMode.linear
    ..exposure = 1.0
    ..environment = EnvironmentMap.empty();

  final receiver = await loadFmatMaterial(
    'assets/materials/spike_receiver.fmat',
  );
  final ground = Node(
    name: 'ground',
    mesh: Mesh(PlaneGeometry(width: 24, depth: 24), receiver),
  );
  scene.add(ground);

  final casters = <Caster>[];
  final cubeMat = await loadFmatMaterial('assets/materials/spike_flat.fmat');
  cubeMat.parameters.setVec4('cut', Vector4(1, 0, 0, 0));
  final cube = Node(
    name: 'cube',
    localTransform: Matrix4.translation(Vector3(-2.0, 1.6, 0)),
    mesh: Mesh(CuboidGeometry(Vector3.all(1.2)), cubeMat),
  );
  scene.add(cube);
  casters.add(Caster('cube', cube));

  Node? jesse;
  Uint8List? jesseBytes;
  if (jessePath.isNotEmpty) {
    jesseBytes = File(jessePath).readAsBytesSync();
  }
  final rnd = math.Random(7);
  for (var i = casters.length; i < casterCount; i++) {
    final Node n;
    if (jesseBytes != null) {
      n = await Node.fromGlbBytes(jesseBytes, onWarning: (_) {});
      jesse ??= n;
      if (flat || recv) {
        final m = recv
            ? receiver
            : await loadFmatMaterial('assets/materials/spike_flat.fmat');
        void swap(Node x) {
          final mesh = x.mesh;
          if (mesh != null) {
            for (final p in mesh.primitives) {
              p.material = m;
            }
          }
          for (final c in x.children) {
            swap(c);
          }
        }

        swap(n);
      }
    } else {
      final m = await loadFmatMaterial('assets/materials/spike_flat.fmat');
      m.parameters.setVec4('col', Vector4(0.2, 0.4, 0.9, 1));
      n = Node(mesh: Mesh(SphereGeometry(radius: 0.6), m));
    }
    n.name = 'caster$i';
    final x = i == 1 ? 2.0 : -8.0 + rnd.nextDouble() * 16;
    final z = i == 1 ? 0.0 : -8.0 + rnd.nextDouble() * 16;
    n.localTransform = Matrix4.translation(
      Vector3(x, jesseBytes == null ? 1.0 : 0.0, z),
    );
    scene.add(n);
    casters.add(Caster('caster$i', n));
  }
  for (final c in casters) {
    collectSkins(c.root, c.skins);
  }

  final lightDir = Vector3(0.45, -1.0, 0.35).normalized(); // travel direction
  const bias = 0.15;
  final camera = PerspectiveCamera(
    position: Vector3(7, 8, 11),
    target: Vector3(0, 0.5, 0),
    fovRadiansY: 50 * degrees2Radians,
  );

  // The atlas: one r32Float strip, a depth attachment for the test.
  final atlasW = tile * casters.length;
  final atlas = gpu.gpuContext.createTexture(
    gpu.StorageMode.devicePrivate,
    atlasW,
    tile,
    format: gpu.PixelFormat.r32Float,
    enableRenderTargetUsage: true,
    enableShaderReadUsage: true,
  );
  final depth = gpu.gpuContext.createTexture(
    gpu.StorageMode.deviceTransient,
    atlasW,
    tile,
    format: gpu.gpuContext.defaultDepthStencilFormat,
    enableRenderTargetUsage: true,
    enableShaderReadUsage: false,
  );
  // A stand-in for random_lookup.d3dtx: 64² RGBA8 noise, nearest + repeat.
  final noise = gpu.gpuContext.createTexture(
    gpu.StorageMode.hostVisible,
    64,
    64,
    format: gpu.PixelFormat.r8g8b8a8UNormInt,
  );
  final nb = Uint8List(64 * 64 * 4);
  for (var i = 0; i < nb.length; i++) {
    nb[i] = rnd.nextInt(256);
  }
  noise.overwrite(ByteData.sublistView(nb));
  final nearest = gpu.SamplerOptions(
    minFilter: gpu.MinMagFilter.nearest,
    magFilter: gpu.MinMagFilter.nearest,
    mipFilter: gpu.MipFilter.nearest,
    widthAddressMode: gpu.SamplerAddressMode.clampToEdge,
    heightAddressMode: gpu.SamplerAddressMode.clampToEdge,
  );
  receiver.parameters
    ..setTexture('tt_shadow_atlas', atlas, sampler: nearest)
    ..setTexture(
      'random_lookup',
      noise,
      sampler: gpu.SamplerOptions(
        minFilter: gpu.MinMagFilter.nearest,
        magFilter: gpu.MinMagFilter.nearest,
        widthAddressMode: gpu.SamplerAddressMode.repeat,
        heightAddressMode: gpu.SamplerAddressMode.repeat,
      ),
    )
    ..setVec4(
      'shadow_atlas',
      Vector4(
        mode == 'shadow' ? casters.length.toDouble() : 0,
        casters.length.toDouble(),
        pcf ? 1 : 0,
        infoTex ? 1 : 0,
      ),
    )
    ..setVec4(
      'shadow_light',
      Vector4(-lightDir.x, -lightDir.y, -lightDir.z, 0.6),
    )
    ..setVec4(
      'shadow_screen',
      Vector4(20 / size[0] * (size[0] / 1280), 20 / size[0] * (size[0] / 1280), tile.toDouble(), 0),
    );

  // The per-caster matrices as a shared data texture (Skin's pattern: a ring
  // of 3 host-visible RGBA32F textures, overwritten once per frame).
  final infoRing = [
    for (var i = 0; i < 3; i++)
      gpu.gpuContext.createTexture(
        gpu.StorageMode.hostVisible,
        4,
        16,
        format: gpu.PixelFormat.r32g32b32a32Float,
      ),
  ];
  var infoCursor = 0;
  final infoFloats = Float32List(4 * 16 * 4);
  var shadowCpuUs = 0;
  var shadowFrames = 0;
  var gpuDoneUs = <int>[];

  // The per-frame shadow work: after Scene.update (items + joints refreshed),
  // before Scene.render. Returns a future completing with the GPU.
  Future<void> shadows({bool waitGpu = false}) {
    final sw = Stopwatch()..start();
    // The tick computed this frame's joint matrices; upload the casters' now
    // (Scene.render's own flush then skips them).
    for (final c in casters) {
      for (final s in c.skins) {
        s.flushJointsUpload();
      }
    }
    final cb = gpu.gpuContext.createCommandBuffer();
    final pass = cb.createRenderPass(
      gpu.RenderTarget.singleColor(
        gpu.ColorAttachment(texture: atlas, clearValue: Vector4(1, 1, 1, 1)),
        depthStencilAttachment: gpu.DepthStencilAttachment(
          texture: depth,
          depthClearValue: 1.0,
        ),
      ),
    );
    for (var i = 0; i < casters.length; i++) {
      final c = casters[i];
      fit(c, lightDir, bias);
      pass.setViewport(
        gpu.Viewport(x: i * tile, y: 0, width: tile, height: tile),
      );
      final enc = ShadowEncoder(
        pass,
        uniformTransients,
        c.raster,
        camera.position,
        ShadowCasterFaces.front,
      );
      for (final it in c.items) {
        enc.submit(it);
      }
      enc.flush();
      if (infoTex) {
        for (var row = 0; row < 3; row++) {
          final r = c.sample.getRow(row);
          infoFloats.setAll((i * 4 + row) * 4, [r.x, r.y, r.z, r.w]);
        }
      } else {
        receiver.parameters.setMat4('shadow_m$i', c.sample);
      }
    }
    if (infoTex) {
      infoCursor = (infoCursor + 1) % 3;
      final t = infoRing[infoCursor];
      t.overwrite(ByteData.sublistView(infoFloats));
      receiver.parameters.setTexture('tt_shadow_info', t, sampler: nearest);
    }
    final t0 = DateTime.now().microsecondsSinceEpoch;
    // Tracked submit: the transient arenas upload + seal their staged
    // uniform/instance blocks just before it.
    rendererSubmissions.submit(cb);
    final id = rendererSubmissions.latestSubmission;
    Future<void> wait() async {
      while (rendererSubmissions.completedThrough < id) {
        await Future<void>.delayed(const Duration(microseconds: 100));
      }
      gpuDoneUs.add(DateTime.now().microsecondsSinceEpoch - t0);
    }

    shadowCpuUs += sw.elapsedMicroseconds;
    shadowFrames++;
    return waitGpu ? wait() : Future<void>.value();
  }

  final rect = ui.Rect.fromLTWH(0, 0, size[0].toDouble(), size[1].toDouble());
  ui.Image? image;
  final frameUs = <int>[];
  Future<void> frame(int i) async {
    final sw = Stopwatch()..start();
    if (alternate && jesse != null) {
      // Move Jesse's root joint (not the node) by ±2 on alternate frames, so
      // only this frame's joint palette puts the shadow on the right side.
      final j = casters[1].skins.first.joints.first!;
      final t = j.localTransform.clone();
      t.setTranslation(
        Vector3(i.isEven ? 0.0 : 2.5, t.getTranslation().y, t.getTranslation().z),
      );
      j.localTransform = t;
    }
    scene.update(1 / 30);
    if (i == 0) {
      for (final c in casters) {
        c.items
          ..clear()
          ..addAll(scene.renderScene.items.where((it) => under(it.sourceNode, c.root)));
      }
      log(
        'casters: ${[for (final c in casters) '${c.name}:${c.items.length} items/${c.skins.length} skins']}',
      );
    }
    if (mode == 'shadow') await shadows();
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder, rect);
    scene.render(camera, canvas, viewport: rect, pixelRatio: 1.0);
    final picture = recorder.endRecording();
    image?.dispose();
    image = await picture.toImage(size[0], size[1]);
    picture.dispose();
    frameUs.add(sw.elapsedMicroseconds);
  }

  for (var i = 0; i < frames; i++) {
    await frame(i);
    await Future<void>.delayed(const Duration(milliseconds: 16));
  }
  final png = await image!.toByteData(format: ui.ImageByteFormat.png);
  File(out).writeAsBytesSync(png!.buffer.asUint8List());
  log('wrote $out (${size[0]}x${size[1]}, $frames frames, last frame ${frames - 1})');
  // Darkened-ground stats of the last frame (left/right half of the image).
  final raw = await image!.toByteData(format: ui.ImageByteFormat.rawRgba);
  var darkL = 0, darkR = 0;
  final w = size[0], h = size[1];
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final o = (y * w + x) * 4;
      final r = raw!.getUint8(o), g = raw.getUint8(o + 1), b = raw.getUint8(o + 2);
      // Shadowed ground: grey well below 0.8 (204) with r == g == b.
      if (r == g && g == b && r < 190 && r > 20) {
        if (x < w ~/ 2) {
          darkL++;
        } else {
          darkR++;
        }
      }
    }
  }
  log('shadowed ground pixels: left=$darkL right=$darkR');

  if (bench > 0) {
    // CPU cost of feeding per-caster matrices as material params: 9 setMat4
    // per receiver material x 1000 materials, vs 1000 setTexture calls.
    final mats = [for (final c in casters) c.sample];
    for (var rep = 0; rep < 3; rep++) {
      final sw = Stopwatch()..start();
      for (var m = 0; m < 1000; m++) {
        for (var i = 0; i < mats.length; i++) {
          receiver.parameters.setMat4('shadow_m$i', mats[i]);
        }
      }
      final t1 = sw.elapsedMicroseconds;
      for (var m = 0; m < 1000; m++) {
        receiver.parameters.setTexture('tt_shadow_atlas', atlas, sampler: nearest);
      }
      log('1000 materials: ${mats.length}x setMat4 ${t1 / 1000} ms, '
          'setTexture ${(sw.elapsedMicroseconds - t1) / 1000} ms');
    }
    frameUs.clear();
    shadowCpuUs = 0;
    shadowFrames = 0;
    for (var i = 0; i < bench; i++) {
      await frame(frames + i);
    }
    frameUs.sort();
    log(
      'bench mode=$mode casters=${casters.length} ${size[0]}x${size[1]} pcf=$pcf: '
      'frame median ${frameUs[frameUs.length ~/ 2] / 1000} ms, '
      'min ${frameUs.first / 1000} ms; shadow CPU encode '
      '${shadowFrames == 0 ? 0 : shadowCpuUs / shadowFrames / 1000} ms/frame',
    );
    // The shadow pass alone, waited on (submit -> completion, queue idle).
    if (mode == 'shadow') {
      gpuDoneUs.clear();
      for (var i = 0; i < 40; i++) {
        scene.update(1 / 30);
        await shadows(waitGpu: true);
      }
      gpuDoneUs.sort();
      log(
        'shadow pass alone (${casters.length} x ${tile}², submit->complete): '
        'median ${gpuDoneUs[gpuDoneUs.length ~/ 2] / 1000} ms, min ${gpuDoneUs.first / 1000} ms',
      );
    }
  }
}
