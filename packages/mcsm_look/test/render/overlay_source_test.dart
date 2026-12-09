import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:test/test.dart';

/// An episode's overlay with its programs and one cooked scene, written
/// into [dir].
void _overlay(String dir) {
  void write(String rel, String text) => (File(
    '$dir/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);
  write('metadata.yml', '# an episode\n');
  write('manifest.json', '{"season": "s1"}');
  write('shaders/buffers.glsl', '');
  write('shaders/programs/Mesh/0/0000000000000000.q0.s0.d0.p0.vert', 'v');
  write('shaders/programs/Mesh/0/0000000000000000.q0.s0.d0.p0.frag', 'f');
  write('cooked/shaders/bundle/metal/Mesh.0.shaderbundle.gz', 'bundle');
  write('cooked/shaders/buffers.glsl', '');
  write(
    'cooked/shaders/programs/Mesh/0/0000000000000000.q0.s0.d0.p0.vert',
    'v',
  );
  write('cooked/Scene/cooked.json', '{"version": $cookVersion}');
  write('cooked/Scene/pool_0.glb', 'pool');
}

void main() {
  late String folder, packed;
  setUpAll(() {
    final tmp = Directory.systemTemp.createTempSync('overlay_source').path;
    addTearDown(() => Directory(tmp).deleteSync(recursive: true));
    folder = '$tmp/folder/ep';
    packed = '$tmp/packed/ep';
    _overlay(folder);
    _overlay(packed);
    packOverlay(packed);
  });

  test("a layer reads its episode's base after its own files", () {
    final tmp = Directory.systemTemp.createTempSync('overlay_layer').path;
    addTearDown(() => Directory(tmp).deleteSync(recursive: true));
    void write(String rel, String text) => (File(
      '$tmp/$rel',
    )..parent.createSync(recursive: true)).writeAsStringSync(text);
    write('ep/metadata.yml', 'dependencies: [s1]\noptions: [male]\n');
    write('ep/cooked/Scene/pool_0.glb', 'base pool');
    write('ep/cooked/Scene/cooked.json', 'base record');
    write('ep_male/metadata.yml', 'dependencies: [ep]\n');
    write('ep_male/cooked/Scene/cooked.json', 'own record');
    final s = OverlaySource('$tmp/ep_male').at('cooked');
    expect(s.folders(''), ['Scene']);
    expect(s.files('Scene')..sort(), ['cooked.json', 'pool_0.glb']);
    expect(utf8.decode(s.read('Scene/cooked.json')), 'own record');
    expect(utf8.decode(s.read('Scene/pool_0.glb')), 'base pool');
  });

  test('an overlay reads and lists the same in both forms', () async {
    expect(File('$packed/shaders/buffers.glsl').existsSync(), isFalse);
    for (final dir in [folder, packed]) {
      final s = OverlaySource(dir);
      expect(s.folders('cooked')..sort(), ['Scene', 'shaders']);
      expect(s.files('cooked/Scene')..sort(), ['cooked.json', 'pool_0.glb']);
      final scene = s.at('cooked').at('Scene');
      expect(scene.label, '$dir/cooked/Scene');
      expect(utf8.decode(scene.read('pool_0.glb')), 'pool');
      expect(utf8.decode(await scene.readAsync('pool_0.glb')), 'pool');
      expect(
        utf8.decode(await Isolate.run(scene.reader('pool_0.glb'))),
        'pool',
      );
      expect(scene.exists('pool_1.glb'), isFalse);
      expect(slicePulledSource(dir)?.label, '$dir/cooked');
      final index = ShaderIndex.load(dir)!;
      expect(index.dir, '$dir/shaders');
      expect(index.shaders.keys.toList()..sort(), [
        'Mesh/0000000000000000.q0.s0.d0.p0.frag',
        'Mesh/0000000000000000.q0.s0.d0.p0.vert',
      ]);
      expect(index.programs, hasLength(1));
      expect(ShaderIndex.loadFrom(slicePulledSource(dir)!)!.shaders.keys, [
        'Mesh/0000000000000000.q0.s0.d0.p0.vert',
      ]);
    }
  });

  test('a loose file is read over the archive entry', () {
    File('$packed/cooked/Scene/pool_0.glb')
      ..createSync(recursive: true)
      ..writeAsStringSync('loose');
    addTearDown(() => File('$packed/cooked/Scene/pool_0.glb').deleteSync());
    PackedLayer.forget(packed);
    final scene = OverlaySource(packed).at('cooked/Scene');
    expect(utf8.decode(scene.read('pool_0.glb')), 'loose');
    expect(scene.files(''), hasLength(2));
  });

  test('an S1 cache is whole without programs, an S2 cache needs its own', () {
    final tmp = Directory.systemTemp.createTempSync('pulled_source').path;
    addTearDown(() => Directory(tmp).deleteSync(recursive: true));
    for (final season in ['s1', 's2']) {
      final dir = '$tmp/$season/ep';
      void write(String rel, String text) => (File(
        '$dir/$rel',
      )..parent.createSync(recursive: true)).writeAsStringSync(text);
      write('metadata.yml', '# an episode\n');
      write('manifest.json', '{"season": "$season"}');
      write('cooked/Scene/cooked.json', '{"version": $cookVersion}');
      expect(
        slicePulledSource(dir)?.label,
        season == 's1' ? '$dir/cooked' : null,
        reason: season,
      );
    }
  });
}
