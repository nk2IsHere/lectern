import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

void main() {
  const start = '- chore: A.chore\n  agent: Jesse\n  track: contribution\n';
  String wrong(String text) {
    try {
      readModChores(text, mod: 'm');
    } on ModChoresError catch (e) {
      return e.message;
    }
    return 'no mistake';
  }

  test('a change with its keys', () {
    final c = readModChores(
      '$start  for: EP106_male\n  clip: Walk.anm\n  reason: Why.\n  keys:\n'
      '    - {at: 1, was: 0.5, now: 1, to: 2, tangent: flat}\n'
      '    - {at: 3, was: {place: [1, 2, 3]}, now: {turn: [0, 0, 0, 1]}}\n'
      '    - {at: 4, now: true, tangent: stepped}\n',
      mod: 'm',
    ).single;
    expect(
      (c.mod, c.file, c.only, c.agent, c.resource, c.track, c.reason),
      (
        'm', 'a.chore', 'ep106_male', 'jesse', 'walk.anm', 'contribution', //
        'Why.',
      ),
    );
    final [a, b, added] = c.keys;
    expect((a.at, a.was, a.now, a.to, a.tangent), (1.0, 0.5, 1.0, 2.0, 4));
    expect((b.was! as ChorePlace).place, [1, 2, 3]);
    expect((b.was! as ChorePlace).turn, isNull);
    expect((b.now! as ChorePlace).turn, [0, 0, 0, 1]);
    expect((added.was, added.now, added.tangent), (null, true, 1));
    expect(readModChores('', mod: 'm'), isEmpty);
    final clip = readModChores(
      '- {clip: Bow.anm, track: Mesh a, name: Mesh b}',
      mod: 'm',
    ).single;
    expect(
      (clip.file, clip.resource, clip.rename),
      ('bow.anm', null, 'Mesh b'),
    );
  });

  test('a sound in the place of another one, behind an option', () {
    final c = readModChores(
      '- {chore: a.chore, clip: AAAA000000000001, sound: bbbb000000000002, '
      'option: webs}',
      mod: 'm',
    ).single;
    expect(
      (c.resource, c.sound, c.option, c.keys.length),
      ('aaaa000000000001', 'bbbb000000000002', 'webs', 0),
    );
    expect(
      wrong('- {chore: a.chore, clip: b, sound: c}'),
      contains('has not the 16 digits'),
    );
    const sound = 'sound: bbbb000000000002';
    expect(wrong('- {chore: a.chore, $sound}'), contains('and the "clip"'));
    expect(
      wrong('- {chore: a, clip: b, $sound, track: t}'),
      contains('no "track"'),
    );
  });

  test('each mistake gives its reason', () {
    expect(wrong('a: 1'), contains('is not a list'));
    expect(wrong('- a: ['), contains('in line'));
    expect(wrong('$start  key: 1\n'), contains('unknown "key"'));
    expect(wrong(start), contains('change 1 (A.chore): it has no "keys"'));
    expect(wrong('- {track: t, keys: [{at: 1}]}'), contains('no "chore"'));
    expect(wrong('$start  name: b\n'), contains('gets another "name"'));
    expect(
      wrong('- {clip: a, agent: b, track: t, name: c}'),
      contains('has no "agent"'),
    );
    expect(
      wrong('- chore: a\n  track: t\n  keys: [{at: 1, was: 1, to: 2}]'),
      contains('no "clip" and no "agent"'),
    );
    String key(String k) => wrong('$start  keys: [{$k}]\n');
    expect(key('was: 1, to: 2'), contains('has no "at"'));
    expect(key('at: 1, was: 1'), contains('no "to", no "now"'));
    expect(key('at: 1, now: 1'), contains('has no "was"'));
    expect(key('at: 1, was: 1, now: true'), contains('of two kinds'));
    expect(key('at: 1, was: 1, tangent: round'), contains('"tangent"'));
    expect(key('at: 1, was: 1, to: soon'), contains('is not a number'));
    expect(
      key('at: 1, was: {place: [1, 2]}, to: 2'),
      contains('not a list of 3 numbers'),
    );
    expect(
      key('at: 1, now: {place: [1, 2, 3]}, tangent: flat'),
      contains('no "place" or no "turn"'),
    );
  });
}
