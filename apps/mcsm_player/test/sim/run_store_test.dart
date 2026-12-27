import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart' show InputReplay;
import 'package:mcsm_player/src/app/launch/args.dart';
import 'package:mcsm_player/src/sim/run_store.dart';

void main() {
  late String live;
  late PlayerArgs args;
  setUp(() {
    final tmp = Directory.systemTemp.createTempSync('run_store');
    addTearDown(() => tmp.deleteSync(recursive: true));
    live = '${tmp.path}/live';
    File('$live/bundles/a.json').createSync(recursive: true);
    File('${tmp.path}/ep/manifest.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('{"season": "s1"}');
    args = PlayerArgs.parse(['--slice=${tmp.path}/ep', '--saves=$live']);
  });

  test('a new run saves in the live store and its replays read a snapshot of '
      'it', () {
    final run = openRunStore(args, log: fail, start: {'kind': 'debug'});
    expect(run.store!.dir, live);
    expect(run.store!.writable, isTrue);
    final kept = run.start!['store']! as String;
    expect(File('$kept/bundles/a.json').existsSync(), isTrue);

    InputReplay replay() => InputReplay.parse(
      '{"mcsmRoute":1,"seed":1,"start":{"store":"$kept"},"t0":0}\n',
    );
    final again = openRunStore(args, log: fail, replay: replay()).store!;
    expect(again.dir, kept);
    expect(again.writable, isFalse);
    expect(again.live, isNull, reason: 'a replay alone saves nothing');
    final goesOn = openRunStore(
      args,
      log: fail,
      replay: replay(),
      goesOn: true,
    ).store!;
    expect(goesOn.writable, isFalse, reason: 'until its replay ends');
    expect(goesOn.live, live);
  });
}
