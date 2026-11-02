// Lua-side chore edits: Chore::SetLength / GetComputedLength, FindAgent,
// the agent-named resource and KeyframedValue::AddSample (see
// formats/telltale/chore.md, "Lua-side chore edits").
import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

ChoreData _chore({bool enabled = true}) => ChoreData.fromJson(
  chore(
    'edit.chore',
    1,
    [
      // Blocks: only the last one's end counts (2.5, not 9).
      resource(
        resName: symbolOf('Hero'),
        agentResource: true,
        flags: 0x8,
        blocks: [(0, 9), (1, 2.5)],
        values: [
          kv('float', 'Speed', [sample(0, 1.0), sample(3, 2.0)]),
        ],
      ),
      resource(
        resName: '2222222222222222',
        enabled: enabled,
        values: [
          kv('float', 'Time', [sample(0, 0.0), sample(4, 1.0)]),
        ],
      ),
    ],
    [
      ('Hero', [0]),
      ('Other', [1]),
    ],
  ),
);

void main() {
  test(
    'the computed length: enabled resources, last block, value max times',
    () {
      expect(_chore().computedLength, 4);
      expect(_chore(enabled: false).computedLength, 3);
    },
  );

  test('SetLength: > 0 sets, -2 computes, else max(old, computed)', () {
    final c = _chore();
    c.setLength(0.5);
    expect(c.length, 0.5);
    c.setLength(0);
    expect(c.length, 4); // max(0.5, 4)
    c.length = 7;
    c.setLength(-1);
    expect(c.length, 7); // max(7, 4)
    c.setLength(-2);
    expect(c.length, 4);
  });

  test('FindAgent by Symbol; the agent-named resource; RemoveAgent', () {
    final c = _chore();
    expect(c.findAgent('other'), 1);
    expect(c.findAgent('Nobody'), -1);
    expect(c.resourceNamed('HERO'), same(c.resources[0]));
    c.agents.removeAt(c.findAgent('Hero'));
    expect(c.agents.map((a) => a.name), ['Other']);
    expect(c.resources, hasLength(2)); // the resources stay
  });

  test('AddSample: creates the value, keeps time order, tangent 0 → 2', () {
    final r = _chore().resources[0];
    r.addSample(
      'Scene: Location Info',
      'LocationInfo',
      2,
      'b',
      tangent: 1,
      newFlags: 0x5480000,
    );
    r.addSample(
      'Scene: Location Info',
      'LocationInfo',
      1,
      'a',
      tangent: 0,
      newFlags: 0,
    );
    r.addSample(
      'Scene: Location Info',
      'LocationInfo',
      2,
      'c',
      tangent: 1,
      newFlags: 0,
    );
    final c = r.controls['Scene: Location Info']!;
    expect(c.crc, symbolOf('Scene: Location Info'));
    expect(c.flags, 0x5480000); // flags only at creation
    expect(c.type, 'LocationInfo');
    expect(
      [for (final k in c.values.keys) (k.time, k.value, k.tangent)],
      [(1.0, 'a', 2), (2.0, 'b', 1), (2.0, 'c', 1)],
    );
    expect(r.valueMaxTimes.reduce((a, b) => a > b ? a : b), 3);
  });
}
