import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/mcsm_tool.dart';
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:test/test.dart';

/// A game folder of made-up overlays and textures and one mod.
final class _Scratch {
  _Scratch() {
    for (final (name, deps) in const [
      ('s1', ''),
      ('s2', ''),
      ('ep201', 's2'),
      ('ep202', 's2'),
    ]) {
      write('game/$name/metadata.yml', 'dependencies: [$deps]\n');
    }
  }

  final dir = slashed(Directory.systemTemp.createTempSync('packs').path);
  String get game => '$dir/game';
  String get root => '$dir/mods';

  void write(String rel, String text) => File('$dir/$rel')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  void bytes(String rel, List<int> b) => File('$dir/$rel')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(b);

  /// Writes the texture [stem] of the overlay [overlay].
  void texture(
    String overlay,
    String stem, {
    Ktx2Format format = Ktx2Format.rgba8Srgb,
    int width = 8,
    int height = 4,
    int levels = 4,
    int sampler = 17,
    int faces = 1,
  }) => bytes(
    'game/$overlay/textures/$stem.ktx2',
    encodeKtx2(
      format: format,
      width: width,
      height: height,
      faces: faces,
      levels: [
        for (var l = 0; l < levels; l++)
          Uint8List(
            faces *
                (width >> l).clamp(1, width) *
                (height >> l).clamp(1, height) *
                format.blockBytes,
          )..fillRange(0, 4, 40),
      ],
      values: {
        'telltale.name': '"$stem.d3dtx"',
        'telltale.samplerState': '$sampler',
        'telltale.colorSpace': format.srgb ? '"srgb"' : '"linear"',
      },
    ),
  );

  /// Writes a picture of one colour into the mod.
  void png(String rel, int width, int height, {int channels = 4, int r = 200}) {
    final p = img.Image(width: width, height: height, numChannels: channels);
    p.clear(img.ColorRgba8(r, 100, 50, 255));
    bytes('mods/pack/$rel', img.encodePng(p));
  }

  void metadata(String deps) => write(
    'mods/pack/metadata.yml',
    'title: Pack\napi: 1\ndependencies: [$deps]\n',
  );

  PlayerMod get mod => PlayerMods.read('$root/pack');

  Future<(int, String)> run(List<String> args) async {
    final out = StringBuffer();
    final code = await buildRunner(
      out: out,
      writeBytes: (_) {},
    ).run(['mods', ...args, '--game', game]);
    return (code ?? 0, '$out');
  }

  Future<(int, String)> prepare() => run(['prepare', '$root/pack']);

  Ktx2 prepared(String rel) =>
      Ktx2.fromBytes(File('$root/.prepared/pack/$rel.ktx2').readAsBytesSync());

  void close() {
    PlayerMods.root = null;
    SliceOverlays.forgetAll();
    Directory(dir).deleteSync(recursive: true);
  }
}

void main() {
  late _Scratch s;
  setUp(() => s = _Scratch());
  tearDown(() => s.close());

  test('a picture takes the form of the texture that it replaces', () async {
    s
      ..texture('s2', 'obj_Door', sampler: 34)
      ..texture('s1', 'obj_flat', format: Ktx2Format.rgba8, levels: 1)
      ..metadata('s1, s2')
      ..png('textures/OBJ_door.png', 32, 16)
      ..png('textures/obj_flat.png', 16, 8, channels: 3);
    final before = File(
      '${s.root}/pack/textures/OBJ_door.png',
    ).readAsBytesSync();
    expect(ModTextures.wanted(s.mod, s.game), isTrue);
    final (code, out) = await s.prepare();
    expect(code, 0, reason: out);
    expect(out, contains('progress: 2/2 '));
    expect(out, contains('pack: 2 textures prepared, 0 left out'));
    expect(ModTextures.wanted(s.mod, s.game), isFalse);
    expect(
      File('${s.root}/pack/textures/OBJ_door.png').readAsBytesSync(),
      before,
    );

    // The game's spelling of the name, its sampler and its colour space.
    final door = s.prepared('textures/obj_Door');
    expect(door.info, containsPair('width', 32));
    expect(door.info, containsPair('mipCount', 6));
    expect(door.info, containsPair('samplerState', 34));
    expect(door.info, containsPair('colorSpace', 'srgb'));
    expect(door.info, containsPair(originalWidth, 8));
    expect(door.info, containsPair(originalHeight, 4));
    final file = File(
      '${s.root}/.prepared/pack/textures/obj_Door.ktx2',
    ).readAsBytesSync();
    expect(readKtx2(file).format, Ktx2Format.bc7Srgb);
    final texels = ktx2Rgba8(file, level: 2).rgba;
    expect(texels[0], closeTo(200, 3));
    expect(texels[1], closeTo(100, 3));
    expect(texels[2], closeTo(50, 3));

    final flat = File(
      '${s.root}/.prepared/pack/textures/obj_flat.ktx2',
    ).readAsBytesSync();
    expect(readKtx2(flat).format, Ktx2Format.bc7);
    expect(readKtx2(flat).levels, hasLength(1));
  });

  test('a picture keeps its alpha in every depth', () async {
    s
      ..texture('s2', 'obj_a8')
      ..texture('s2', 'obj_a16')
      ..texture('s2', 'obj_grey')
      ..metadata('s2');
    for (final (name, format, channels) in const [
      ('obj_a8', img.Format.uint8, 4),
      ('obj_a16', img.Format.uint16, 4),
      ('obj_grey', img.Format.uint8, 1),
    ]) {
      final p = img.Image(
        width: 8,
        height: 4,
        format: format,
        numChannels: channels,
      );
      for (final x in p) {
        x
          ..setRgb(p.maxChannelValue, p.maxChannelValue, 0)
          ..a = p.maxChannelValue ~/ 2;
      }
      s.bytes('mods/pack/textures/$name.png', img.encodePng(p));
    }
    await s.prepare();
    List<int> first(String name) => ktx2Rgba8(
      File('${s.root}/.prepared/pack/textures/$name.ktx2').readAsBytesSync(),
    ).rgba.sublist(0, 4);
    for (final name in ['obj_a8', 'obj_a16']) {
      expect(first(name)[0], closeTo(255, 2));
      expect(first(name)[3], closeTo(127, 2));
    }
    expect(first('obj_grey').last, 255);
    expect(first('obj_grey')[1], first('obj_grey')[0]);
  });

  test('the overlays read the prepared texture with the old size', () async {
    s
      ..texture('s2', 'obj_door')
      ..texture('s2', 'obj_other')
      ..metadata('s2')
      ..png('textures/obj_door.png', 32, 16);
    await s.prepare();
    PlayerMods.shipped = false;
    PlayerMods.root = s.root;
    PlayerMods.setOn('pack', true);
    final slice = '${s.game}/s2';
    // BC7 as sRGB of 32 by 16 with six levels.
    expect(replacedTextures(slice), {
      'obj_door': (width: 32, height: 16, vkFormat: 146, levels: 6),
    });
    expect(
      packTextureFile(slice, 'obj_door')!.path,
      contains('/.prepared/pack/textures/'),
    );
    expect(sliceTextureInfo(slice, 'obj_door'), containsPair('width', 8));
    expect(Ktx2.open(slice, 'obj_door')!.info, containsPair('width', 32));
    expect(packTextureFile(slice, 'obj_other'), isNull);
    PlayerMods.setOn('pack', false);
    expect(replacedTextures(slice), isEmpty);
    expect(overlayTextureFile(slice, 'obj_door')!.path, contains('/game/s2/'));
  });

  test('textures of one name in different forms get a file each', () async {
    s
      ..texture('s1', 'obj_door', format: Ktx2Format.rgba8)
      ..texture('s2', 'obj_door')
      ..texture('ep201', 'obj_door', sampler: 5)
      ..texture('ep202', 'obj_door', sampler: 5)
      ..metadata('s1, s2')
      ..png('textures/obj_door.png', 8, 4)
      ..png('ep202/textures/obj_door.png', 8, 4, r: 90);
    final (code, out) = await s.prepare();
    expect(code, 0, reason: out);
    expect(s.prepared('textures/obj_door').info['colorSpace'], 'linear');
    expect(s.prepared('s2/textures/obj_door').info['colorSpace'], 'srgb');
    expect(s.prepared('ep201/textures/obj_door').info['samplerState'], 5);
    int red(String rel) => ktx2Rgba8(
      File('${s.root}/.prepared/pack/$rel.ktx2').readAsBytesSync(),
    ).rgba.first;
    expect(red('ep201/textures/obj_door'), closeTo(200, 3));
    expect(red('ep202/textures/obj_door'), closeTo(90, 3));
  });

  test('a file for one episode finds the texture of its season', () async {
    s
      ..texture('s2', 'obj_door')
      ..metadata('s2')
      ..png('ep201/textures/obj_door.png', 8, 4);
    await s.prepare();
    expect(s.prepared('ep201/textures/obj_door').info['width'], 8);
    expect(Directory('${s.root}/.prepared/pack/textures').existsSync(), false);
  });

  test('a file that cannot replace a texture is left out', () async {
    s
      ..texture('s2', 'obj_door')
      ..texture('s2', 'obj_wide')
      ..texture('s2', 'obj_sky', width: 4, levels: 1, faces: 6)
      ..texture('s2', 'obj_bad')
      ..metadata('s2')
      ..png('textures/obj_door.png', 8, 4)
      ..png('textures/obj_wide.png', 8, 8)
      ..png('textures/obj_sky.png', 4, 4)
      ..png('textures/obj_none.png', 4, 4)
      ..bytes('mods/pack/textures/obj_bad.png', utf8.encode('no picture'));
    final (code, out) = await s.prepare();
    expect(code, 0);
    expect(out, contains('1 textures prepared, 4 left out'));
    final left = ModTextures.leftOut(s.mod);
    expect(left['textures/obj_wide.png'], contains('other proportions'));
    expect(left['textures/obj_sky.png'], contains('not a flat picture'));
    expect(left['textures/obj_none.png'], contains('no texture'));
    expect(left['textures/obj_bad.png'], contains('PNG'));
    expect(ModTextures.wanted(s.mod, s.game), isFalse);
  });

  test('a KTX2 file keeps its texels', () async {
    final level = Uint8List.fromList([for (var i = 0; i < 32; i++) i * 7]);
    Uint8List made(Ktx2Format f, int w, int h, List<Uint8List> levels) =>
        encodeKtx2(format: f, width: w, height: h, levels: levels);
    s
      ..texture('s2', 'obj_door')
      ..texture('s2', 'obj_half')
      ..texture('s2', 'obj_cut')
      ..metadata('s2')
      ..bytes(
        'mods/pack/textures/obj_door.ktx2',
        made(Ktx2Format.bc3, 8, 4, [level]),
      )
      ..bytes(
        'mods/pack/textures/obj_half.ktx2',
        made(Ktx2Format.rgba16f, 8, 4, [Uint8List(8 * 4 * 8)]),
      )
      ..bytes(
        'mods/pack/textures/obj_cut.ktx2',
        made(Ktx2Format.bc3, 8, 4, [Uint8List(16)]),
      );
    await s.prepare();
    final k = readKtx2(
      File('${s.root}/.prepared/pack/textures/obj_door.ktx2').readAsBytesSync(),
    );
    expect(k.format, Ktx2Format.bc3Srgb);
    expect(k.levels.single, level);
    final left = ModTextures.leftOut(s.mod);
    expect(left['textures/obj_half.ktx2'], contains('BC7'));
    expect(left['textures/obj_cut.ktx2'], contains('damaged'));
  });

  test('a run that ended early goes on from its finished textures', () async {
    s
      ..texture('s2', 'obj_door')
      ..texture('s2', 'obj_wide')
      ..metadata('s2')
      ..png('textures/obj_door.png', 8, 4)
      ..png('textures/obj_wide.png', 8, 4);
    // Longer than the head of a KTX2 file and unlike a texture made anew.
    final done = List.filled(48, 7);
    // As an ended run leaves it, with one texture done.
    final part = '${s.root}/.prepared/pack.part';
    s
      ..bytes(
        'mods/.prepared/pack.part/begun',
        utf8.encode(ModTextures.stampOf(s.mod, s.game)),
      )
      ..bytes('mods/.prepared/pack.part/textures/obj_door.ktx2', done);
    final (code, out) = await s.prepare();
    expect(code, 0);
    expect(out, contains('2 textures prepared'));
    final at = '${s.root}/.prepared/pack';
    expect(File('$at/textures/obj_door.ktx2').readAsBytesSync(), done);
    expect(File('$at/textures/obj_wide.ktx2').lengthSync(), greaterThan(80));
    expect(File('$at/begun').existsSync(), isFalse);
    expect(Directory(part).existsSync(), isFalse);
    // Another picture makes the finished textures worthless.
    s
      ..bytes('mods/.prepared/pack.part/begun', utf8.encode('other'))
      ..bytes('mods/.prepared/pack.part/textures/obj_door.ktx2', done);
    await s.prepare();
    expect(s.prepared('textures/obj_door').info['width'], 8);
  });

  test('a failed run leaves the prepared textures as they were', () async {
    s
      ..texture('s2', 'obj_door')
      ..metadata('s2')
      ..png('textures/obj_door.png', 8, 4);
    await s.prepare();
    // A game texture that does not read ends the next run.
    s
      ..bytes('game/s2/textures/obj_door.ktx2', [1, 2, 3])
      ..png('textures/obj_door.png', 16, 8);
    await expectLater(s.prepare(), throwsA(anything));
    expect(s.prepared('textures/obj_door').info['width'], 8);
    expect(ModTextures.wanted(s.mod, s.game), isTrue);
  });

  test('textures writes the flat textures of an episode as PNG', () async {
    s
      ..texture('ep201', 'obj_door')
      ..texture('ep201', 'obj_sky', width: 4, levels: 1, faces: 6);
    final (code, out) = await s.run(['textures', 'ep201', '${s.dir}/out']);
    expect(code, 0, reason: out);
    expect(out, contains('1 textures written'));
    final p = img.decodePng(
      File('${s.dir}/out/obj_door.png').readAsBytesSync(),
    )!;
    expect((p.width, p.height), (8, 4));
    expect(p.getPixel(0, 0).r, 40);
    expect(File('${s.dir}/out/obj_sky.png').existsSync(), isFalse);
  });
}
