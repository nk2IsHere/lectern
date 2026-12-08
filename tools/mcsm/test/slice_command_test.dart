import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:args/command_runner.dart';
import 'package:mcsm_look/mcsm_look.dart' show sliceTextureInfo;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/mcsm_tool.dart';
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:scene/scene.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import 'support/asset_bytes.dart';

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('slice');
    MetaHandle h(String f) => MetaHandle(crc64OfName(f));
    buildFakeInstall(
      '${dir.path}/game',
      archives: {
        'a.ttarch2': {
          'a.scene': sceneBytes('a.scene', [
            (
              'a.scene',
              propertySet([], [
                ('Voice', 'Handle<SoundData>', h('42.wav')),
                ('LightEnv Probe Data', 'Handle<LightProbeData>', h('x.probe')),
              ]),
            ),
            ('Hero', propertySet(['hero.prop'], [])),
            (
              'Box',
              propertySet(
                ['box.prop'],
                [('Fog Override settings', 'bool', true)],
              ),
            ),
            ('Head', propertySet(['head.prop'], [])),
            ('Lamp', propertySet(['module_light.prop'], [])),
          ]),
          'b.scene': sceneBytes('b.scene', [
            ('b.scene', propertySet([], [('Scene Render Priority', 'int', 5)])),
            ('Widget', propertySet([], [('Runtime: Visible', 'bool', false)])),
          ]),
          'module_light.prop': propBytes([], [
            ('Light Type', 'int', 1),
            ('Light Intensity', 'float', 2.5),
          ]),
          'head.prop': propBytes([], [
            ('Skeleton File', 'Handle<Skeleton>', h('rig.skl')),
            ('D3D Mesh', 'Handle<D3DMesh>', h('tri.d3dmesh')),
          ]),
          'hero.prop': propBytes([], [
            ('Skeleton File', 'Handle<Skeleton>', h('rig.skl')),
            ('D3D Mesh List', 'DCArray<Handle<D3DMesh>>', [h('tri.d3dmesh')]),
          ]),
          'box.prop': propBytes([], [
            ('D3D Mesh', 'Handle<D3DMesh>', h('tri.d3dmesh')),
          ]),
          'rig.skl': skeletonBytes([('root', -1)]),
          'Master Bank.strings.bank': fevBytes(
            strings: {'01234567-89ab-cdef-0123-456789abcdef': 'event:/a'},
          ),
          '42.wav': voiceWavBytes(
            Uint8List.fromList([...mpegFrame(1), 0, 0, 0, 0, ...mpegFrame(2)]),
          ),
          'tri.d3dmesh': triangleMeshBytes('red.d3dtx'),
          'red.d3dtx': bc1TextureBytes('red.d3dtx'),
          'x.probe': probeBytes(t: 1, p: 4),
          'random_lookup.d3dtx': bc1TextureBytes('random_lookup.d3dtx'),
        },
      },
      resdescs: {
        '_resdesc_50_A.lua': resdescSource(
          name: 'A',
          priority: 0,
          mode: 'constant',
          archives: ['a.ttarch2'],
        ),
      },
    );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test(
    'agents carry typed local keys and their parents; added scenes keep their scene agent',
    () async {
      final out = StringBuffer();
      final code = await buildRunner(out: out, writeBytes: (_) {}).run([
        'slice',
        '--into=folder',
        '${dir.path}/game',
        'a.scene',
        '--out',
        '${dir.path}/o',
        '--add-scenes',
        'b.scene',
      ]);
      expect(code, 0, reason: out.toString());
      final m =
          jsonDecode(
                File('${dir.path}/o/slices/a/manifest.json').readAsStringSync(),
              )
              as Map;
      final agents = (m['agents'] as List).cast<Map>();
      final box = agents.firstWhere((a) => a['name'] == 'Box');
      expect(box['localKeys'], {
        hex64(crc64OfName('Fog Override settings')): {
          'type': 'bool',
          'value': true,
        },
      });
      expect(box['parents'], ['box.prop']);
      final b = agents.firstWhere((a) => a['name'] == 'b.scene');
      expect((b['kind'], b['scene']), ('scene', 'b.scene'));
      expect(
        agents.firstWhere((a) => a['name'] == 'Widget')['scene'],
        'b.scene',
      );
      expect(m['scenes'], [
        {'name': 'a.scene', 'renderPriority': null},
        {'name': 'b.scene', 'renderPriority': 5},
      ]);
    },
  );

  test(
    'slice converts a scene closure: rig, rigid mesh, texture, records, manifest',
    () async {
      final out = StringBuffer();
      final code = await buildRunner(out: out, writeBytes: (_) {}).run([
        'slice',
        '--into=folder',
        '${dir.path}/game',
        'a.scene',
        '--out',
        '${dir.path}/o',
      ]);
      expect(code, 0, reason: out.toString());
      final s = '${dir.path}/o/slices/a';
      final rig = readGlb(File('$s/rigs/hero.glb').readAsBytesSync());
      expect(validateGltf(rig.json, rig.bin), isEmpty);
      expect(rig.json['skins'] as List, hasLength(1));
      expect(File('$s/meshes/tri.glb').existsSync(), isTrue);
      expect(File('$s/textures/red.ktx2').existsSync(), isTrue);
      expect(File('$s/textures/red.png').existsSync(), isFalse);
      expect(File('$s/json/scene/a.scene.json').existsSync(), isTrue);
      final m = jsonDecode(File('$s/manifest.json').readAsStringSync()) as Map;
      final agents = (m['agents'] as List).cast<Map>();
      final hero = agents.firstWhere((a) => a['name'] == 'Hero');
      expect(hero['kind'], 'character');
      expect((hero['outputs'] as Map)['rig'], 'rigs/hero.glb');
      expect(agents.firstWhere((a) => a['name'] == 'Box')['kind'], 'mesh');
      // A skinned prop with a single D3D Mesh gets a rig too.
      expect(
        (agents.firstWhere((a) => a['name'] == 'Head')['outputs']
            as Map)['rig'],
        'rigs/head.glb',
      );
      expect(File('$s/rigs/head.glb').existsSync(), isTrue);
      final skl =
          jsonDecode(File('$s/skeletons/rig.json').readAsStringSync()) as Map;
      expect(
        (skl['joints'] as List).cast<Map>().every(
          (j) => j.containsKey('resourceGroups'),
        ),
        isTrue,
      );
      // Each joint's mirror bone index (here every joint is its own).
      expect(
        [for (final j in (skl['joints'] as List).cast<Map>()) j['mirror']],
        [for (var i = 0; i < (skl['joints'] as List).length; i++) i],
      );
      expect(m['references'], isA<List>());
      final doc = readFscene(File('$s/scenes/a.fscene').readAsStringSync());
      final heroNode = doc.nodes.values.firstWhere((n) => n.name == 'Hero');
      expect(heroNode.instance!.source.key, '../rigs/hero.glb');
      expect(File('$s/audio/voice/42.mp3').readAsBytesSync(), [
        ...mpegFrame(1),
        ...mpegFrame(2),
      ]);
      expect(
        (m['assets'] as List).cast<Map>().any(
          (a) => a['kind'] == 'voice' && a['source'] == '42.wav',
        ),
        isTrue,
      );
      final voice = (m['assets'] as List).cast<Map>().firstWhere(
        (a) => a['kind'] == 'voice',
      );
      expect(
        (
          voice['numSamples'],
          voice['rate'],
          voice['channels'],
          voice['trailingBytes'],
        ),
        (2304, 44100, 1, 0),
      );
      final symbols =
          jsonDecode(File('$s/audio/event_symbols.json').readAsStringSync())
              as Map;
      expect(
        symbols[hex64(crc64OfName('{01234567-89ab-cdef-0123-456789abcdef}'))],
        'event:/a',
      );
      final probe = (m['assets'] as List).cast<Map>().firstWhere(
        (a) => a['kind'] == 'probe',
      );
      expect(probe['status'], 'converted', reason: '$probe');
      final ph = jsonDecode(File('$s/probes/x.json').readAsStringSync()) as Map;
      expect([ph['version'], ph['tetrahedra'], ph['probes']], [1, 1, 4]);
      expect(File('$s/probes/x.bin').lengthSync(), 72 + 80 * 4);
      expect(File('$s/textures/red.json').existsSync(), isFalse);
      final side = sliceTextureInfo(s, 'red')!;
      expect(side.keys, containsAll(['uvScale', 'specularGlossExponent']));
      // The shadow apply's sRandomLookup joins every slice.
      expect(File('$s/textures/random_lookup.ktx2').existsSync(), isTrue);
      final lamp = agents.firstWhere((a) => a['name'] == 'Lamp');
      expect(lamp['kind'], 'light');
      final keys = lamp['keys'] as Map;
      expect(keys['Light Type'] ?? keys[hex64(crc64OfName('Light Type'))], 1);
      // Every agent carries the props its scene sets on it (3d review C1: a
      // snapshot emitter's event name lives only there).
      final box = agents.firstWhere((a) => a['name'] == 'Box');
      final boxKeys = box['keys'] as Map;
      expect(
        boxKeys['Fog Override settings'] ??
            boxKeys[hex64(crc64OfName('Fog Override settings'))],
        true,
      );
      expect(out.toString(), contains('0 failed'));
    },
  );

  test(
    'project banks from the bank map join the slice; audio records are written',
    () async {
      MetaHandle h(String f) => MetaHandle(crc64OfName(f));
      final fsb = fsb5Bytes(
        Uint8List.fromList([...mpegFrame(1), ...mpegFrame(2)]),
      );
      buildFakeInstall(
        '${dir.path}/bm',
        archives: {
          'a.ttarch2': {
            'a.scene': sceneBytes('a.scene', [
              ('a.scene', propertySet([], [])),
              (
                'amb',
                propertySet([], [
                  (
                    'Sound Ambience - Definition',
                    'Handle<SoundAmbience::AmbienceDefinition>',
                    h('x.ambience'),
                  ),
                ]),
              ),
            ]),
            'x.ambience': metaBytes(
              MetaObject(
                'SoundAmbience::AmbienceDefinition',
                fields: {'mEvents': <Object?>[]},
              ),
            ),
            '_Project.soundeventbankmap': metaBytes(
              MetaObject(
                'SoundEventBankMap',
                fields: {
                  'mBankMap': MetaMap([
                    (
                      'Minecraft',
                      ['Master Bank', 'Master Bank.strings', 'Common'],
                    ),
                  ]),
                  'mbLoadAllBanksGlobally': true,
                },
              ),
            ),
            'Master Bank.bank': eventFevBytes(fsb: fsb),
            // Listed in the map like the real one; read for paths, not converted.
            'Master Bank.strings.bank': fevBytes(
              strings: {'01234567-89ab-cdef-0123-456789abcdef': 'event:/a'},
            ),
            'Common.bank': eventFevBytes(fsb: fsb),
          },
        },
        resdescs: {
          '_resdesc_50_A.lua': resdescSource(
            name: 'A',
            priority: 0,
            mode: 'constant',
            archives: ['a.ttarch2'],
          ),
        },
      );
      final out = StringBuffer();
      final code = await buildRunner(out: out, writeBytes: (_) {}).run([
        'slice',
        '--into=folder',
        '${dir.path}/bm',
        'a.scene',
        '--out',
        '${dir.path}/bm-out',
      ]);
      expect(code, 0, reason: '$out');
      final s = '${dir.path}/bm-out/slices/a';
      final m = jsonDecode(File('$s/manifest.json').readAsStringSync()) as Map;
      final banks = [
        for (final a in (m['assets'] as List).cast<Map>())
          if (a['kind'] == 'bank') a['source'],
      ]..sort();
      expect(banks, ['Common.bank', 'Master Bank.bank']);
      expect(File('$s/json/ambience/x.ambience.json').existsSync(), isTrue);
      expect(
        File(
          '$s/json/soundeventbankmap/_Project.soundeventbankmap.json',
        ).existsSync(),
        isTrue,
      );
      // Only the no-episode note (constant-set fixture), no bank-map warning.
      expect(
        (m['warnings'] as List).where(
          (w) => '$w'.contains('soundeventbankmap'),
        ),
        isEmpty,
      );
    },
  );

  test(
    'slice mounts only the scene\'s episode (profile in the manifest)',
    () async {
      buildFakeInstall(
        '${dir.path}/eps',
        archives: {
          'ep101.ttarch2': {
            'Minecraft101.prop': propBytes(['project_base.prop'], []),
            'project_base.prop': propBytes([], []),
            'Boot.lua': buildLua52Chunk(
              code: [iABC(31, 0, 1, 0)],
              constants: ['project_audio', 'unrelated text'],
            ),
            'project_audio.prop': propBytes([], [
              ('Volume Master', 'float', 1.0),
            ]),
            'project_unused.prop': propBytes([], []),
            'ep.scene': sceneBytes('ep.scene', [
              ('hero', propertySet(['x.prop'], [])),
            ]),
            'x.prop': propBytes([], [('Marker', 'String', 'ep101')]),
          },
          'ep102.ttarch2': {
            'Minecraft102.prop': propBytes([], []),
            'x.prop': propBytes([], [('Marker', 'String', 'ep102')]),
          },
        },
        resdescs: {
          for (final (n, p) in [('101', 101), ('102', 102)])
            '_resdesc_50_Minecraft$n.lua': resdescSource(
              name: 'Minecraft$n',
              priority: p,
              mode: 'bootable',
              archives: ['ep$n.ttarch2'],
            ),
        },
      );
      final out = StringBuffer();
      final code = await buildRunner(out: out, writeBytes: (_) {}).run([
        'slice',
        '--into=folder',
        '${dir.path}/eps',
        'ep.scene',
        '--option=female',
        '--out',
        '${dir.path}/eps-out',
      ]);
      expect(code, 0, reason: '$out');
      final sliceDir = '${dir.path}/eps-out/slices/ep';
      final m =
          jsonDecode(File('$sliceDir/manifest.json').readAsStringSync()) as Map;
      // 3a: skeleton groups, project banks, events.json mixer/returns.
      expect(m['converter'], '3g-r2');
      expect(m['profile'], {
        'episodeSet': 'Minecraft101',
        'options': {'jesse': 'female'},
        'enabledSets': ['Minecraft101'],
      });
      expect(
        File('$sliceDir/json/prop/x.prop.json').readAsStringSync(),
        contains('ep101'),
      );
      // Props the Lua names and the set's config prop come with their
      // parents; others don't.
      for (final p in ['project_audio', 'Minecraft101', 'project_base']) {
        expect(
          File('$sliceDir/json/prop/$p.prop.json').existsSync(),
          isTrue,
          reason: p,
        );
      }
      expect(
        File('$sliceDir/json/prop/project_unused.prop.json').existsSync(),
        isFalse,
      );
      final sets = (sliceRecord(sliceDir, 'resourceSets')! as List).cast<Map>();
      final s101 = sets.firstWhere((x) => x['name'] == 'Minecraft101');
      final s102 = sets.firstWhere((x) => x['name'] == 'Minecraft102');
      expect(
        (s101['mode'], s101['priority'], s101['enabled']),
        ('bootable', 101, true),
      );
      expect(
        s101['files'],
        containsAll(['Boot.lua', 'Minecraft101.prop', 'x.prop']),
      );
      expect(s102['enabled'], isFalse);
      expect(s102['files'], isEmpty);
      // A scene the given episode doesn't hold is a usage error, not a failed slice.
      await expectLater(
        buildRunner(out: StringBuffer(), writeBytes: (_) {}).run([
          'slice',
          '--into=folder',
          '${dir.path}/eps',
          'ep.scene',
          '--episode=Minecraft102',
          '--option=female',
          '--out',
          '${dir.path}/eps-out2',
        ]),
        throwsA(
          isA<UsageException>().having(
            (e) => e.message,
            'm',
            allOf(contains('ep.scene'), contains('Minecraft102')),
          ),
        ),
      );
    },
  );

  Future<(int?, String, Map)> sliceWithBank(
    String name,
    Uint8List bank, {
    Map<String, Uint8List> extra = const {},
  }) async {
    buildFakeInstall(
      '${dir.path}/$name',
      archives: {
        'a.ttarch2': {
          'a.scene': sceneBytes('a.scene', [('a.scene', propertySet([], []))]),
          'Master Bank.bank': bank,
          ...extra,
        },
      },
      resdescs: {
        '_resdesc_50_A.lua': resdescSource(
          name: 'A',
          priority: 0,
          mode: 'constant',
          archives: ['a.ttarch2'],
        ),
      },
    );
    final out = StringBuffer();
    final code = await buildRunner(out: out, writeBytes: (_) {}).run([
      'slice',
      '--into=folder',
      '${dir.path}/$name',
      'a.scene',
      '--out',
      '${dir.path}/$name-out',
    ]);
    final m =
        jsonDecode(
              File(
                '${dir.path}/$name-out/slices/a/manifest.json',
              ).readAsStringSync(),
            )
            as Map;
    final asset = (m['assets'] as List).cast<Map>().firstWhere(
      (a) => a['kind'] == 'bank',
    );
    return (code, out.toString(), asset);
  }

  final mp3Fsb = fsb5Bytes(
    Uint8List.fromList([...mpegFrame(1), ...mpegFrame(2)]),
  );

  test('without a project bank map the slice warns but succeeds', () async {
    final (code, out, _) = await sliceWithBank(
      'nomap',
      eventFevBytes(fsb: mp3Fsb),
    );
    expect(code, 0, reason: out);
    final m =
        jsonDecode(
              File(
                '${dir.path}/nomap-out/slices/a/manifest.json',
              ).readAsStringSync(),
            )
            as Map;
    expect(
      (m['warnings'] as List).where((w) => '$w'.contains('soundeventbankmap')),
      hasLength(1),
    );
  });

  test(
    'an unreadable project bank map warns; the slice still completes',
    () async {
      final (code, out, _) = await sliceWithBank(
        'badmap',
        eventFevBytes(fsb: mp3Fsb),
        extra: {
          '_Project.soundeventbankmap': Uint8List.fromList(
            utf8.encode('not a meta file'),
          ),
        },
      );
      // The manifest is written; the map's own record is the one failure.
      expect(code, 1, reason: out);
      final m =
          jsonDecode(
                File(
                  '${dir.path}/badmap-out/slices/a/manifest.json',
                ).readAsStringSync(),
              )
              as Map;
      expect(
        (m['warnings'] as List).where((w) => '$w'.contains('unreadable')),
        hasLength(1),
      );
      final assets = (m['assets'] as List).cast<Map>();
      expect(
        [
          for (final a in assets)
            if (a['status'] == 'failed') a['source'],
        ],
        ['_Project.soundeventbankmap'],
      );
      expect(
        [
          for (final a in assets)
            if (a['kind'] == 'bank') a['source'],
        ],
        ['Master Bank.bank'],
      );
    },
  );

  test(
    'banks carry their event model: model.json, events.json → sample file',
    () async {
      final (code, out, asset) = await sliceWithBank(
        'ev',
        eventFevBytes(fsb: mp3Fsb),
      );
      expect(code, 0, reason: out);
      expect(asset['status'], 'converted');
      final bankDir = '${dir.path}/ev-out/slices/a/audio/banks/Master Bank';
      final events =
          jsonDecode(File('$bankDir/events.json').readAsStringSync()) as Map;
      expect(events['problems'], isEmpty);
      final ev = (events['events'] as List).single as Map;
      final placed =
          ((ev['timeline'] as Map)['instruments'] as List).single as Map;
      final file = ((placed['instrument'] as Map)['waveform'] as Map)['file'];
      expect(file, 'sample_0.mp3');
      expect(File('$bankDir/$file').existsSync(), isTrue);
      final model =
          jsonDecode(File('$bankDir/model.json').readAsStringSync()) as Map;
      expect(model['formatVersion'], 63);
      final bankJson =
          jsonDecode(File('$bankDir/bank.json').readAsStringSync()) as Map;
      expect(bankJson['eventModel'], {
        'events': 1,
        'tally': {'unnamed|waveforms': 1},
        'problems': 0,
      });
    },
  );

  test(
    'a bank whose model fails still writes samples, but is partial',
    () async {
      final (code, out, asset) = await sliceWithBank(
        'junk',
        eventFevBytes(fsb: mp3Fsb, junk: true),
      );
      expect(code, 1);
      expect(out, contains('1 failed'));
      expect(asset['status'], 'partial');
      expect(asset['modelError'], contains('ABCD'));
      expect(
        File(
          '${dir.path}/junk-out/slices/a/audio/banks/Master Bank/sample_0.mp3',
        ).existsSync(),
        isTrue,
      );
    },
  );

  test(
    'a bank whose events cannot resolve keeps its samples, but is partial',
    () async {
      final (code, out, asset) = await sliceWithBank(
        'loop',
        eventFevBytes(fsb: mp3Fsb, selfPlaylist: true),
      );
      expect(code, 1);
      expect(out, contains('1 failed'));
      expect(asset['status'], 'partial');
      expect(
        File(
          '${dir.path}/loop-out/slices/a/audio/banks/Master Bank/sample_0.mp3',
        ).existsSync(),
        isTrue,
      );
    },
  );

  test('waveforms of a bank without sounds are event problems', () async {
    final (code, _, asset) = await sliceWithBank('nosnd', eventFevBytes());
    expect(code, 1);
    expect(asset['status'], 'partial');
    expect(asset['eventProblems'], 1);
  });

  test(
    'bank samples that fail are counted: partial asset, non-zero exit',
    () async {
      buildFakeInstall(
        '${dir.path}/bad',
        archives: {
          'a.ttarch2': {
            'a.scene': sceneBytes('a.scene', [
              ('a.scene', propertySet([], [])),
            ]),
            'Master Bank.bank': fevBytes(
              fsb: fsb5Bytes(Uint8List(16), codec: 15, setupCrc: 0x12345678),
            ),
          },
        },
        resdescs: {
          '_resdesc_50_A.lua': resdescSource(
            name: 'A',
            priority: 0,
            mode: 'constant',
            archives: ['a.ttarch2'],
          ),
        },
      );
      final out = StringBuffer();
      final code = await buildRunner(out: out, writeBytes: (_) {}).run([
        'slice',
        '--into=folder',
        '${dir.path}/bad',
        'a.scene',
        '--out',
        '${dir.path}/o2',
      ]);
      expect(code, 1);
      expect(out.toString(), contains('1 failed'));
      final m =
          jsonDecode(
                File(
                  '${dir.path}/o2/slices/a/manifest.json',
                ).readAsStringSync(),
              )
              as Map;
      final bank = (m['assets'] as List).cast<Map>().firstWhere(
        (a) => a['kind'] == 'bank',
      );
      expect(bank['status'], 'partial');
      expect(bank['sampleErrors'], 1);
    },
  );

  test('a slice into its archive holds the files of the folder form', () async {
    Future<void> slice(String into, String to) async {
      final out = StringBuffer();
      final code = await buildRunner(out: out, writeBytes: (_) {}).run([
        'slice',
        '--into=$into',
        '${dir.path}/game',
        'a.scene',
        '--out',
        '${dir.path}/$to',
        '--add-scenes',
        'b.scene',
      ]);
      expect(code, 0, reason: out.toString());
    }

    await slice('folder', 'f');
    await slice('archive', 'a');
    final folder = '${dir.path}/f/slices/a';
    final packed = '${dir.path}/a/slices/a';
    expect(
      [for (final e in Directory(packed).listSync()) e.path.split('/').last],
      ['a.zip'],
    );
    final files = [
      for (final e in Directory(folder).listSync(recursive: true))
        if (e is File) e.path.substring(folder.length + 1),
    ]..sort();
    expect(files, contains('manifest.json'));
    expect(slicePaths(packed), files);
    for (final rel in files) {
      expect(
        overlayGameFile(packed, rel)!.bytes(),
        File('$folder/$rel').readAsBytesSync(),
        reason: rel,
      );
    }
    final names = PackedLayer.at(packed)!.archive!.names();
    expect(names.last, 'manifest.json');
    // The cook puts the packed slice's cooked files into its cooked
    // archive, the same files as the folder's.
    for (final args in [
      ['--agents', '--symbols', '--branches', '--schedule'],
      <String>[],
    ]) {
      for (final s in [folder, packed]) {
        final out = StringBuffer();
        final code = await buildRunner(
          out: out,
          writeBytes: (_) {},
        ).run(['cook', s, ...args]);
        expect(code, 0, reason: out.toString());
      }
    }
    expect(
      [for (final e in Directory(packed).listSync()) e.path.split('/').last]
        ..sort(),
      ['a.zip', 'cooked.zip'],
    );
    final cooked = [
      for (final e in Directory(folder).listSync(recursive: true))
        if (e is File) e.path.substring(folder.length + 1),
    ]..sort();
    expect(cooked, contains('cooked/agents.json'));
    expect(slicePaths(packed), cooked);
    for (final rel in cooked) {
      expect(
        overlayGameFile(packed, rel)!.bytes(),
        File('$folder/$rel').readAsBytesSync(),
        reason: rel,
      );
    }
    expect(PackedLayer.at(packed)!.cooked!.names().take(2), [
      'cooked/schedule.json',
      'cooked/agents.json',
    ]);
    final out = StringBuffer();
    await expectLater(
      buildRunner(out: out, writeBytes: (_) {}).run([
        'slice',
        '--into=archive',
        '${dir.path}/game',
        'a.scene',
        '--out',
        '${dir.path}/o',
        '--only=textures',
      ]),
      throwsA(isA<UsageException>()),
    );
  });
}
