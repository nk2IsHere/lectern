import 'dart:convert';
import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart';
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:test/test.dart';

void main() {
  for (final packed in [false, true]) {
    group(packed ? 'packed' : 'folder', () => _tests(packed: packed));
  }
}

void _tests({required bool packed}) {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('slice_index'));
  tearDown(() => dir.deleteSync(recursive: true));

  /// The slice's index, read from its archive when [packed].
  SliceIndex open() {
    if (packed) packOverlay(dir.path);
    return SliceIndex(dir.path);
  }

  void write(String path, Object json) {
    File('${dir.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(json));
  }

  void slice() {
    write('manifest.json', {
      'season': 's1',
      'agents': [
        {
          'name': 'Olivia',
          'kind': 'character',
          'skeleton': 'skM1_olivia.skl',
          'translation': [1.0, 0.0, 0.0],
          'rotation': [0.0, 0.0, 0.0, 1.0],
        },
        {'name': 'cam_A', 'kind': 'camera', 'skeleton': null},
      ],
      'references': [
        {
          'ref': 'aaaa000000000001',
          'kind': 'SoundEventData',
          'event': 'event:/x',
        },
      ],
    });
    write('skeletons/skM1_olivia.json', {
      'joints': [
        {
          'name': 'r',
          'parent': -1,
          'localPos': [0.0, 1.0, 0.0],
          'localQuat': [0.0, 0.0, 0.0, 1.0],
          'resourceGroups': {'AG_Root': 1.0},
        },
        {
          'name': 'h',
          'parent': 0,
          'localPos': [0.0, 0.5, 0.0],
          'localQuat': [0.0, 0.0, 0.0, 1.0],
          'resourceGroups': {'AG_Face': 0.5},
        },
      ],
    });
    write('json/chore/a.chore.json', file(chore('a.chore', 2, [], [])));
    File('${dir.path}/animations/skM1_olivia/walk.glb')
      ..createSync(recursive: true)
      ..writeAsBytesSync(
        glbBytes(nodes: ['r', 'h'], animations: [], extras: {'length': 1.0}),
      );
    write('json/landb/x_english.landb.json', {
      'root': {
        'mLanguageResources': {
          r'$map': [
            [
              7,
              {
                'mResName': {r'$sym': 'bbbb000000000007', 'name': '7.lang'},
                'mID': 7,
                'mhAnimation': {r'$handle': '0000000000000000', 'file': ''},
                'mResolvedLocalData': {'mPrefix': 'OLIVIA', 'mText': 'Hi.'},
                'mFlags': 72,
              },
            ],
            [
              8,
              {
                'mResName': {r'$sym': 'bbbb000000000008', 'name': '8.lang'},
                'mID': 8,
                'mhAnimation': {r'$handle': '1234', 'file': '5.anm'},
                'mhVoiceData': {r'$handle': '5678', 'file': '5.wav'},
                'mResolvedLocalData': {'mPrefix': 'JESSE', 'mText': 'Yo.'},
                'mFlags': 72,
              },
            ],
          ],
        },
      },
    });
  }

  test('agents, skeletons, chores, clips, lines and events', () {
    slice();
    final s = open();
    expect(s.agent('olivia')!.name, 'Olivia');
    expect(s.agent('Olivia')!.skeleton, 'skM1_olivia');
    expect(s.agent('cam_A')!.skeleton, isNull);
    final sk = s.skeleton('skM1_olivia')!;
    expect(sk.joints.map((j) => j.name), ['r', 'h']);
    expect(sk.joints[1].resourceGroups, {'AG_Face': 0.5});
    expect(sk.joints[0].rest.translation.y, 1);
    expect(s.chore('a.chore')!.name, 'a.chore');
    expect(identical(s.chore('a.chore'), s.chore('a.chore')), isTrue);
    expect(s.chore('missing.chore'), isNull);
    expect(s.clip('skM1_olivia', 'walk.anm')!.joints, ['r', 'h']);
    expect(s.clip('skM1_olivia', 'nope.anm'), isNull);
    final l = s.line('bbbb000000000007')!;
    expect((l.id, l.speaker, l.text, l.clip), (7, 'OLIVIA', 'Hi.', '7'));
    // A line borrowing another recording plays that clip.
    expect(s.line('bbbb000000000008')!.clip, '5');
    // A line can borrow another's recording (mhVoiceData), else <id>.
    expect(s.line('bbbb000000000008')!.voice, '5');
    expect(l.voice, '7');
    expect(s.eventPath('aaaa000000000001'), 'event:/x');
    expect(s.lineById(8)!.nameCrc, 'bbbb000000000008');
    expect(s.lineById(99), isNull);
  });

  // A shown scene's close lets go of the clips not asked for since the one
  // before: one still held is the same object when asked again (a snapshot
  // still names it), one nothing holds is parsed again.
  test('clips let go at a scene close come back as themselves while held', () {
    slice();
    final s = open();
    final loads = <String>[];
    s.onLoad = (kind, name, ms) => loads.add(name);
    var held = s.clip('skM1_olivia', 'walk.anm');
    expect(s.loosenClips(), 0, reason: 'asked since the last close');
    expect(s.loosenClips(), 1, reason: 'not asked since');
    expect(s.snapKeyOfClip(held!), 'skM1_olivia/walk.anm');
    expect(identical(s.clip('skM1_olivia', 'walk.anm'), held), isTrue);
    expect(loads, ['skM1_olivia/walk.anm'], reason: 'no parse while held');
    s.loosenClips();
    expect(s.loosenClips(), 1);
    held = null;
    expect(s.clip('skM1_olivia', 'walk.anm')!.joints, ['r', 'h']);
  });

  // Chores go the same way, but one Lua changed (its length, an agent, a
  // key: game state on the object) is held for good, also when it was
  // changed while let go.
  test('chores let go at a scene close unless Lua changed them', () {
    slice();
    File(
      '${dir.path}/json/chore/a.chore.json',
    ).copySync('${dir.path}/json/chore/b.chore.json');
    final s = open();
    final loads = <String>[];
    s.onLoad = (kind, name, ms) => loads.add(name);
    var a = s.chore('a.chore');
    final b = s.chore('b.chore')!..setLength(9);
    s.loosenClips();
    expect(s.loosenClips(), 1, reason: 'a, not the changed b');
    expect(s.snapKeyOfChore(a!), 'a.chore');
    expect(identical(s.chore('a.chore'), a), isTrue, reason: 'held: itself');
    expect(identical(s.chore('b.chore'), b), isTrue);
    s.loosenClips();
    s.loosenClips();
    a.setLength(4);
    s.loosenClips();
    s.loosenClips();
    expect(s.chore('a.chore')!.length, 4, reason: 'changed while let go');
    expect(loads, ['a.chore', 'b.chore'], reason: 'nothing parsed again');
    s.loosenClips();
    a = null;
  });

  // perf: a lazy load reports its cost (the profiler's load.* sections and
  // the preloader's hitches); names resolve case-insensitively through one
  // directory listing per folder, not one per lookup.
  test('loads are reported once each; case-insensitive names resolve; a '
      'file added later still resolves', () {
    slice();
    final s = open();
    final loads = <(String, String)>[];
    s.onLoad = (kind, name, ms) {
      expect(ms, greaterThanOrEqualTo(0));
      loads.add((kind, name));
    };
    expect(s.chore('A.CHORE')!.name, 'a.chore');
    s.chore('a.chore');
    expect(s.clip('skM1_olivia', 'WALK.anm'), isNotNull);
    expect(s.chore('missing.chore'), isNull);
    expect(loads, [
      ('chore', 'a.chore'),
      ('clip', 'skM1_olivia/walk.anm'),
      ('chore', 'missing.chore'),
    ]);
    // A packed overlay lists its loose files once, when it is first read.
    if (packed) return;
    write('json/chore/late.chore.json', file(chore('late.chore', 1, [], [])));
    expect(s.chore('late.chore'), isNotNull, reason: 'exact names still stat');
  });

  test('every entry knows its place in allAgents, runtime ones after the '
      'manifest\'s (replicas name entries by it)', () {
    slice();
    final s = open();
    final a = s.addRuntimeAgent('obj_x', {'kind': 'lookAt'});
    final all = s.allAgents.toList();
    for (final (i, e) in all.indexed) {
      expect(e.index, i);
      expect(s.agentAt(i), same(e));
    }
    expect(a.index, all.length - 1);
  });

  test('a runtime agent (AgentCreate) resolves by name, case-insensitively, '
      'and is marked runtime-only', () {
    slice();
    final s = open();
    final a = s.addRuntimeAgent('obj_lookAtOlivia', {
      'kind': 'lookAt',
      'attachAgent': 'Olivia',
    });
    expect(s.agent('OBJ_LOOKATOLIVIA'), same(a));
    expect((a.name, a.kind, a.skeleton), ('obj_lookAtOlivia', 'lookAt', null));
    expect(s.isRuntimeAgent('obj_lookatolivia'), isTrue);
    expect(s.isRuntimeAgent('Olivia'), isFalse);
    expect(s.agents.map((x) => x.name), contains('obj_lookAtOlivia'));
  });

  test('a runtime agent takes its skeleton from its entry, through a '
      'snapshot too (the in-world QTE arrows are skinned)', () {
    slice();
    final s = open();
    s.addRuntimeAgent('ui_arrow', {
      'kind': 'other',
      'skeleton': 'ui_quicktimeEvent_arrow.skl',
    });
    expect(s.agent('ui_arrow')!.skeleton, 'ui_quicktimeEvent_arrow');
    final w = SnapWriter(SnapRegistry());
    s.snapWrite(w);
    final again = open()..snapRead(SnapReader(SnapRegistry(), w.takeBytes()));
    expect(again.agent('ui_arrow')!.skeleton, 'ui_quicktimeEvent_arrow');
  });

  test('agent keys: one per case-folded name, new names of run-time agents '
      'next, the same keys after a snapshot', () {
    slice();
    final s = open();
    final manifest = s.agentKeyCount;
    final olivia = s.agentKey('Olivia');
    expect(olivia, s.agentKey('OLIVIA'));
    expect(olivia, greaterThanOrEqualTo(0));
    expect(s.agentKey('nobody'), -1);
    for (final a in s.allAgents) {
      expect(a.key, s.agentKey(a.name));
    }
    // A name asked before its agent exists gets the new key.
    final late = s.addRuntimeAgent('nobody', {'kind': 'other'});
    expect(late.key, manifest);
    expect(s.agentKey('Nobody'), manifest);
    expect(s.isRuntimeKey(late.key), isTrue);
    // A run-time agent of a manifest name takes that key and answers it.
    final again = s.addRuntimeAgent('olivia', {'kind': 'other'});
    expect(again.key, olivia);
    expect(s.agentKeyCount, manifest + 1);
    expect(s.isRuntimeKey(olivia), isTrue);
    expect(s.agentOfKey(olivia), same(again));
    final w = SnapWriter(SnapRegistry());
    s.snapWrite(w);
    final read = open()..snapRead(SnapReader(SnapRegistry(), w.takeBytes()));
    expect(read.agentKeyCount, s.agentKeyCount);
    expect(
      [for (final a in read.allAgents) a.key],
      [for (final a in s.allAgents) a.key],
    );
    expect(read.isRuntimeKey(olivia), isTrue);
  });

  // Agent names are unique per scene only: ui_header.scene and
  // ui_headerBig.scene both hold "ui_header_reference".
  test(
    'the same name in two scenes: both kept per scene; lookup is first-wins',
    () {
      write('manifest.json', {
        'season': 's1',
        'agents': [
          {'name': 'ref', 'kind': 'other', 'scene': 'a.scene', 'x': 1},
          {'name': 'ref', 'kind': 'other', 'scene': 'b.scene', 'x': 2},
        ],
      });
      final s = open();
      expect(s.agent('ref')!.json['x'], 1);
      expect(
        [
          for (final a in s.allAgents)
            if (a.name == 'ref') a.json['scene'],
        ],
        ['a.scene', 'b.scene'],
      );
    },
  );

  group('errors name the file (plan global constraint)', () {
    test('a missing manifest', () {
      expect(
        () => open(),
        throwsA(
          isA<FormatException>().having(
            (e) => '$e',
            'msg',
            contains('manifest.json'),
          ),
        ),
      );
    });

    test('a malformed chore and a broken clip', () {
      slice();
      File(
        '${dir.path}/json/chore/bad.chore.json',
      ).writeAsStringSync('{"root": {"\$type": "Chore"}}');
      File(
        '${dir.path}/animations/skM1_olivia/broken.glb',
      ).writeAsBytesSync([1, 2, 3]);
      final s = open();
      expect(
        () => s.chore('bad.chore'),
        throwsA(
          isA<FormatException>().having(
            (e) => '$e',
            'msg',
            contains('bad.chore.json'),
          ),
        ),
      );
      expect(
        () => s.clip('skM1_olivia', 'broken.anm'),
        throwsA(
          isA<FormatException>().having(
            (e) => '$e',
            'msg',
            contains('broken.glb'),
          ),
        ),
      );
    });
  });

  group('props', () {
    Map<String, Object?> prop(
      List<Map<String, Object?>> props, {
      List<String> parents = const [],
    }) => {
      'root': {
        r'$type': 'PropertySet',
        'parents': [
          for (final p in parents) {r'$handle': '0', 'file': p},
        ],
        'props': props,
      },
    };
    Map<String, Object?> kvp(String name, Object? v) => {
      'type': 'float',
      'key': {r'$sym': symbolOf(name)},
      'value': v,
    };

    test('a prop merges its parents (own keys win), keyed by Symbol', () {
      slice();
      write('json/prop/base.prop.json', prop([kvp('A', 1.0), kvp('B', 2.0)]));
      write(
        'json/prop/lens.prop.json',
        prop([kvp('B', 3.0)], parents: ['base.prop']),
      );
      final s = open();
      final p = s.prop('lens.prop')!;
      expect((p[symbolOf('A')], p[symbolOf('B')]), (1.0, 3.0));
      expect(s.prop('nope.prop'), isNull);
    });

    test("an agent's value: its own keys, then its props in order", () {
      slice();
      write(
        'json/prop/cam.prop.json',
        prop([kvp('Field of View', 60.0), kvp('Z', 9.0)]),
      );
      write('manifest.json', {
        'season': 's1',
        'agents': [
          {
            'name': 'cam_A',
            'kind': 'camera',
            'skeleton': null,
            'keys': {'Field of View': 35.0},
            'props': ['cam.prop'],
          },
        ],
      });
      final s = open();
      expect(s.agentValue('cam_A', 'Field of View'), 35.0);
      expect(s.agentValue('cam_a', 'Z'), 9.0);
      expect(s.agentValue('cam_A', 'Nope'), isNull);
    });
  });

  group('prefetch (perf spec R4 B-b)', () {
    test('a prefetched chore and clip are cached; the sync getter returns '
        'the same instance without a load', () async {
      slice();
      final s = open()..jobs = JobPool(workers: 2);
      final loads = <String>[];
      s.onLoad = (kind, name, ms) => loads.add('$kind $name');
      final done = <String>[];
      s.onPrefetched = (kind, name, chore, _) => done.add('$kind $name');
      await s.prefetchChore('a.chore');
      await s.prefetchClip('skM1_olivia', 'walk.anm');
      await s.prefetchChore('missing.chore');
      expect(loads, isEmpty);
      expect(done, ['chore a.chore', 'clip skM1_olivia/walk.anm']);
      final c = s.chore('a.chore');
      expect(c!.name, 'a.chore');
      expect(identical(s.chore('a.chore'), c), isTrue);
      expect(s.clip('skM1_olivia', 'walk.anm')!.joints, ['r', 'h']);
      expect(loads, isEmpty, reason: 'served from the prefetched cache');
      expect(s.chore('missing.chore'), isNull);
      expect(loads, ['chore missing.chore'], reason: 'absent: loaded in place');
    });

    // Perf (hitches at cuts): the dialog lookahead frees what it prefetched
    // for a branch the dialog didn't take.
    test('evict drops a prefetched entry the game never asked for, in '
        'flight too; used ones stay', () async {
      slice();
      File(
        '${dir.path}/json/chore/a.chore.json',
      ).copySync('${dir.path}/json/chore/b.chore.json');
      final s = open()..jobs = JobPool(workers: 2);
      final loads = <String>[];
      s.onLoad = (kind, name, ms) => loads.add('$kind $name');
      await s.prefetchChore('a.chore');
      await s.prefetchClip('skM1_olivia', 'walk.anm');
      expect(s.unusedBytes, greaterThan(0));
      s.clip('skM1_olivia', 'walk.anm');
      final clipKey = SliceIndex.clipKey('skM1_olivia', 'walk.anm');
      expect(s.evict('clip', clipKey), isFalse, reason: 'used');
      expect(s.evict('chore', SliceIndex.choreKey('a.chore')), isTrue);
      expect(s.unusedBytes, 0);
      s.chore('a.chore');
      expect(loads, ['chore a.chore'], reason: 'parsed again when asked');
      // Dropped while its worker runs: the result never lands.
      final f = s.prefetchChore('b.chore');
      expect(s.evict('chore', 'b.chore'), isTrue);
      await f;
      expect(s.cachedChore('b.chore'), isNull);
      expect(s.unusedBytes, 0);
    });

    // A closed scene's prefetches the game never asked for are listed for
    // the preloader to drop once a close has passed since they were made.
    test('prefetches not asked for are listed by the close they came '
        'before', () async {
      slice();
      final s = open()..jobs = JobPool(workers: 2);
      await s.prefetchChore('a.chore');
      expect(s.closeCount, 0);
      expect(s.unusedBefore(0), isEmpty);
      s.loosenClips();
      expect(s.unusedBefore(s.closeCount), ['chore a.chore']);
      expect(s.unusedBefore(s.closeCount - 1), isEmpty);
      s.chore('a.chore');
      expect(s.unusedBefore(s.closeCount), isEmpty, reason: 'asked for');
    });

    test(
      'a sync request while in flight loads in place (a hitch once warm) '
      'and the late worker result does not replace it (Review Focus 1)',
      () async {
        slice();
        final s = open()
          ..jobs = JobPool(workers: 1)
          ..warm = true;
        final hitches = <String>[];
        s.onHitch = (kind, name, ms) => hitches.add('$kind $name');
        final f = s.prefetchChore('a.chore');
        final sync = s.chore('a.chore');
        await f;
        expect(identical(s.chore('a.chore'), sync), isTrue);
        expect(hitches, ['chore a.chore']);
      },
    );

    test('a malformed file: the prefetch completes without caching; the sync '
        'getter still throws its FormatException (Review Focus 2)', () async {
      slice();
      File('${dir.path}/json/chore/bad.chore.json')
        ..createSync(recursive: true)
        ..writeAsStringSync('{');
      final s = open()..jobs = JobPool(workers: 1);
      await s.prefetchChore('bad.chore');
      expect(() => s.chore('bad.chore'), throwsFormatException);
    });
  });

  // Episode M0 (R2): agents are (name, scene); lookups follow the live scene.
  group('per-scene agents', () {
    void twoScenes() {
      write('manifest.json', {
        'season': 's1',
        'scene': 's1.scene',
        'scenes': [
          {'name': 's1.scene', 'kind': '3d', 'fscene': 'scenes/s1.fscene'},
          {'name': 's2.scene', 'kind': '3d', 'fscene': 'scenes/s2.fscene'},
          {'name': 'logic.scene', 'kind': 'logic'},
        ],
        'agents': [
          {
            'name': 'A',
            'kind': 'mesh',
            'skeleton': null,
            'scene': 's1.scene',
            'keys': {'k': 1},
          },
          {
            'name': 'A',
            'kind': 'mesh',
            'skeleton': null,
            'scene': 's2.scene',
            'keys': {'k': 2},
          },
          {
            'name': 'logic_game',
            'kind': 'other',
            'skeleton': null,
            'scene': 'logic.scene',
            'keys': {},
          },
        ],
      });
    }

    test('an explicit scene, then the live resolver, then the first entry', () {
      twoScenes();
      final s = open();
      expect(s.agent('a')!.scene, 's1.scene');
      expect(s.agent('A', scene: 's2.scene')!.scene, 's2.scene');
      expect(s.agentValue('A', 'k'), 1);
      final s2 = s.allAgents.firstWhere((a) => a.scene == 's2.scene');
      s.liveAgent = (k) => k == s.agentKey('a') ? s2 : null;
      expect(s.agent('A'), same(s2));
      expect(s.agentValue('A', 'k'), 2);
      expect(s.agentValueOf(s.agent('A', scene: 's1.scene')!, 'k'), 1);
      expect(s.sceneList.map((c) => (c.name, c.kind, c.fscene)), [
        ('s1.scene', '3d', 'scenes/s1.fscene'),
        ('s2.scene', '3d', 'scenes/s2.fscene'),
        ('logic.scene', 'logic', null),
      ]);
    });

    // Two open scenes with an agent of the same name: an agent's own chore
    // (its scene given) drives the name only while the name finds that
    // scene's agent, so a hidden scene's idles leave the shown one's alone.
    test('a scene-scoped chore drives a name only while its scene is live', () {
      twoScenes();
      final s = open();
      final e = ChoreEngine(s);
      final s2 = s.allAgents.firstWhere((a) => a.scene == 's2.scene');
      s.liveAgent = (k) => k == s.agentKey('a') ? s2 : null;
      expect(e.live('A', null), isTrue);
      expect(e.live('A', 's2.scene'), isTrue);
      expect(e.live('A', 's1.scene'), isFalse);
      // A name the scene has no agent of (a logic agent) stays driven.
      expect(e.live('logic_game', 's1.scene'), isTrue);
    });

    // Agent::Find sees live agents only: with the game's resolver set, a 3D
    // scene's agent that isn't live resolves to nothing by name (its scene's
    // sets are never written from another scene); the logic and UI agents
    // and an explicit scene still resolve.
    test('with a live resolver, a non-live 3D agent is not found by name', () {
      twoScenes();
      final s = open()..liveAgent = (_) => null;
      expect(s.agent('A'), isNull);
      expect(s.agentValue('A', 'k'), isNull);
      expect(s.agent('A', scene: 's2.scene')!.scene, 's2.scene');
      expect(s.agent('logic_game')!.scene, 'logic.scene');
    });

    test('an episode slice: its set and kind', () {
      twoScenes();
      final s = open();
      expect(s.isEpisode, isTrue);
      expect(s.episodeSet, isNull);
    });
  });

  test('a file held for a resource set loads only while the set is on '
      '(the main menu\'s Minecraft101 crowd idles in a later episode)', () {
    write('manifest.json', {
      'season': 's1',
      'agents': <Object>[],
      'files': {
        'd3dmesh': ['m_block.d3dmesh'],
      },
      'setFiles': {
        'Minecraft101': ['idle_crowd.chore', 'm_block.d3dmesh'],
      },
    });
    for (final n in ['idle_crowd', 'own']) {
      write('json/chore/$n.chore.json', {
        'root': {
          r'$type': 'Chore',
          'mName': '$n.chore',
          'mLength': 1.0,
          'mFlags': 0,
          r'$extra': {'resources': <Object>[], 'agents': <Object>[]},
        },
      });
    }
    final s = open();
    // No gate set: everything the slice holds loads.
    expect(s.chore('idle_crowd.chore'), isNotNull);
    var on = false;
    s.setEnabled = (set) => set == 'Minecraft101' && on;
    expect(s.chore('Idle_Crowd.chore'), isNull);
    expect(s.fileNamed('m_block.d3dmesh'), isNull);
    expect(s.chore('own.chore'), isNotNull);
    on = true;
    expect(s.chore('idle_crowd.chore'), isNotNull);
    expect(s.fileNamed('M_Block.d3dmesh'), 'm_block.d3dmesh');
  });

  test('a name that is not there reads no listing of a folder', () {
    slice();
    write('json/prop/a.prop.json', {
      'root': {'props': <Object>[], 'parents': <Object>[]},
    });
    final s = open()..readClipFolders();
    final had = sliceListings;
    for (final n in ['b', 'c']) {
      expect(s.chore('$n.chore'), isNull);
      expect(s.clip('skM1_olivia', '$n.anm'), isNull);
      expect(s.propClip('$n.anm'), isNull);
      expect(s.prop('$n.prop'), isNull);
    }
    // A name in another case is the same name.
    expect(s.chore('A.Chore'), isNotNull);
    expect(s.clip('skM1_olivia', 'WALK.anm'), isNotNull);
    expect(s.prop('A.PROP'), isNotNull);
    expect(sliceListings, had);
    // A clip that another skeleton has is still found.
    expect(s.clip('SKM1_Olivia', 'Walk.anm'), isNotNull);
  });

  test('a chore named after a voice line has that line alone', () {
    slice();
    write('json/landb/x_english.landb.json', {
      'root': {
        'mLanguageResources': {
          r'$map': [
            [
              7,
              {
                'mResName': {r'$sym': 'bbbb000000000007'},
                'mID': 7,
                'mResolvedLocalData': {'mPrefix': 'JESSE', 'mText': 'Hi.'},
              },
            ],
          ],
        },
      },
    });
    final i = open(), c = i.chore('say_7.chore')!;
    expect(c.agents.single.name, 'speaker');
    final r = c.resources.single;
    expect((r.kind, r.nameCrc), (ResourceKind.languageRes, 'bbbb000000000007'));
    // Without a recording it takes a moment.
    expect((c.length, r.resLength), (1.5, 1.5));
    expect(i.chore('say_8.chore'), isNull);
    expect(i.chore('say_x.chore'), isNull);
  });
}
