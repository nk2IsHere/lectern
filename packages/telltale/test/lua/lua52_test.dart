import 'dart:typed_data';

import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

// Opcodes used below.
const move = 0,
    loadk = 1,
    gettabup = 6,
    settable = 10,
    newtable = 11,
    concat = 22,
    call = 29,
    ret = 31,
    setlist = 36;
int k(int i) => 0x100 | i;

void main() {
  // local set = {}; set.name = "X"; set.priority = 350
  // set.gameDataArchives = { _currentDirectory .. "a.ttarch2" }; RegisterSetDescription(set)
  final constants = <Object?>[
    'name', 'X', 'priority', 350, '_currentDirectory', 'a.ttarch2', //
    'gameDataArchives', 'RegisterSetDescription',
  ];
  final code = [
    iABC(newtable, 0, 0, 0),
    iABC(settable, 0, k(0), k(1)),
    iABC(settable, 0, k(2), k(3)),
    iABC(newtable, 1, 1, 0),
    iABC(gettabup, 2, 0, k(4)),
    iABx(loadk, 3, 5),
    iABC(concat, 2, 2, 3),
    iABC(setlist, 1, 1, 1),
    iABC(settable, 0, k(6), 1),
    iABC(gettabup, 1, 0, k(7)),
    iABC(move, 2, 0, 0),
    iABC(call, 1, 2, 1),
    iABC(ret, 0, 1, 0),
  ];

  test('parses header and prototype', () {
    final c = LuaChunk.parse(buildLua52Chunk(code: code, constants: constants));
    expect(c.header.version, 0x52);
    expect(c.header.numberSize, 4);
    expect(c.main.code, code);
    expect(c.main.constants[3], 350.0);
    expect(c.main.upvalueNames, ['_ENV']);
  });

  test('the literals leave out the names of fields and globals', () {
    final c = LuaChunk.parse(buildLua52Chunk(code: code, constants: constants));
    expect(c.main.literals, ['X', 'a.ttarch2']);
    // A key that is no Lua name, or a reserved word, is a quoted literal.
    final keys = LuaChunk.parse(
      buildLua52Chunk(
        code: [
          iABC(newtable, 0, 0, 0),
          iABC(settable, 0, k(0), k(2)),
          iABC(settable, 0, k(1), k(2)),
          iABC(ret, 0, 1, 0),
        ],
        constants: const ['my key', 'end', 1],
      ),
    );
    expect(keys.main.literals, ['my key', 'end']);
  });

  test('8-byte numbers are supported too', () {
    final c = LuaChunk.parse(
      buildLua52Chunk(code: code, constants: constants, numberSize: 8),
    );
    expect(c.main.constants[3], 350.0);
  });

  test('straight-line evaluator builds and registers the table', () {
    final registered = <LuaTable>[];
    final env = LuaTable()
      ..['_currentDirectory'] = 'C:/game/'
      ..['RegisterSetDescription'] = (List<Object?> args) {
        registered.add(args.single as LuaTable);
        return const <Object?>[];
      };
    runStraightLine(
      LuaChunk.parse(buildLua52Chunk(code: code, constants: constants)).main,
      env,
    );
    final set = registered.single;
    expect(set['name'], 'X');
    expect(set['priority'], 350.0);
    expect((set['gameDataArchives'] as LuaTable).toList(), [
      'C:/game/a.ttarch2',
    ]);
  });

  test('unsupported opcode is a format error', () {
    final c = LuaChunk.parse(
      buildLua52Chunk(code: [iABC(32, 0, 0, 0)], constants: const []),
    );
    expect(
      () => runStraightLine(c.main, LuaTable()),
      throwsA(isA<TelltaleFormatError>()),
    );
  });

  test('truncated chunk is a format error', () {
    final bytes = buildLua52Chunk(code: code, constants: constants);
    expect(
      () => LuaChunk.parse(bytes.sublist(0, 40)),
      throwsA(isA<TelltaleFormatError>()),
    );
  });

  test('trailing bytes after the main function are a format error', () {
    final bytes = buildLua52Chunk(code: code, constants: constants);
    expect(
      () => LuaChunk.parse(Uint8List.fromList([...bytes, 0])),
      throwsA(isA<TelltaleFormatError>()),
    );
  });

  test('table keys normalise integral floats to ints', () {
    final t = LuaTable()..[1.0] = 'a';
    expect(t[1], 'a');
    expect(t.toList(), ['a']);
  });
}
