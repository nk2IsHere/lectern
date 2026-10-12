import 'dart:io';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

/// The silent-failure convention: Lua sees nil, "" or nothing; we see a
/// dev-log line. No Dart exception leaves a binding or the frame.
void main() {
  late SessionFixture f;
  setUp(
    () => f = SessionFixture(
      prepare: (fx) => File('${fx.path}/json/chore/bad.chore.json')
        ..createSync(recursive: true)
        ..writeAsStringSync('{"root": {"\$type": "Chore"}}'),
    ),
  );
  tearDown(() => f.close());

  test('an unreadable chore plays as a missing one, logged by name', () {
    f.run('rec(ChorePlay("bad"), ChoreGetLength("bad"), "after")');
    f.tick();
    expect(f.out, ['nil 0 after']);
    expect(f.log.where((l) => l.contains('bad.chore')), hasLength(1));
  });

  test('a binding that throws a Dart error returns nothing and is logged', () {
    f.session.lua.api.bind('Boom', (L) => throw StateError('kaboom'));
    f.run('rec(select("#", Boom()), "after")');
    expect(f.out, ['0 after']);
    expect(
      f.log.where(
        (l) => l.startsWith('ScriptError: Boom') && l.contains('kaboom'),
      ),
      hasLength(1),
    );
  });

  test('a Lua error raised by a binding still reaches Lua', () {
    f.session.lua.api.bind('Raise', (L) => throw LuaError('raised'));
    f.run('rec(pcall(Raise))');
    expect(f.out, ['false raised']);
  });

  test(
    'vector tables read their fields with tonumber (a numeric string counts)',
    () {
      f.run(
        'rec(VectorLength({x = "3", y = 4, z = 0}), VectorLength({x = "no", y = 4, z = 0}))',
      );
      expect(f.out, ['5 4']);
    },
  );
}
