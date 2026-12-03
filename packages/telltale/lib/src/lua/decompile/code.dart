import '../lua52.dart';
import 'constant.dart';
import 'java_text.dart';

/// The Lua 5.2 opcodes in the order of their numbers.
enum Op {
  move,
  loadK,
  loadKx,
  loadBool,
  loadNil,
  getUpval,
  getTabUp,
  getTable,
  setTabUp,
  setUpval,
  setTable,
  newTable,
  self,
  add,
  sub,
  mul,
  div,
  mod,
  pow,
  unm,
  not,
  len,
  concat,
  jmp,
  eq,
  lt,
  le,
  test,
  testSet,
  call,
  tailCall,
  ret,
  forLoop,
  forPrep,
  tforCall,
  tforLoop,
  setList,
  closure,
  vararg,
  extraArg,
}

/// The instructions of a function, addressed by line. The line of an
/// instruction is its index plus one.
class Code {
  Code(this._code);
  final List<int> _code;

  int get length => _code.length;

  Op op(int line) {
    final o = _code[line - 1] & 0x3F;
    if (o >= Op.values.length) throw StateError('illegal opcode $o');
    return Op.values[o];
  }

  int a(int line) => (_code[line - 1] >> 6) & 0xFF;
  int b(int line) => (_code[line - 1] >> 23) & 0x1FF;
  int c(int line) => (_code[line - 1] >> 14) & 0x1FF;
  int bx(int line) => (_code[line - 1] >> 14) & 0x3FFFF;
  int sbx(int line) => bx(line) - 131071;
  int codepoint(int line) => _code[line - 1];
}

/// The form of a chunk's numbers.
enum NumberForm { float4, double8, int4, int8 }

/// A function of the chunk with the state that decompiling it shares across
/// the decompilers of its closures, the names of its upvalues.
class LuaFn {
  LuaFn(this.proto, this.parent, this.numbers)
    : code = Code(proto.code),
      upvalueNames = [for (final n in proto.upvalueNames) n],
      constants = [for (final k in proto.constants) _constant(k, numbers)] {
    while (upvalueNames.length < proto.upvalues.length) {
      upvalueNames.add('');
    }
  }

  final LuaProto proto;
  final LuaFn? parent;
  final NumberForm numbers;
  final Code code;
  final List<String> upvalueNames;
  final List<Constant> constants;
  late final List<LuaFn> children = [
    for (final p in proto.protos) LuaFn(p, this, numbers),
  ];

  int get numParams => proto.numParams;
  int get maxStack => proto.maxStackSize;
  bool get isVararg => proto.isVararg;
  int get numUpvalues => proto.upvalues.length;

  /// A function without line info and locals, whose names are lost.
  bool get stripped => proto.lineInfo.isEmpty && proto.locals.isEmpty;
}

Constant _constant(Object? k, NumberForm numbers) => switch (k) {
  null => Constant.nil(),
  final bool v => Constant.boolean(v),
  final String v => Constant.string(v),
  final int v => Constant.number(v.toDouble(), v.toString()),
  final double v => Constant.number(
    v,
    numbers == NumberForm.float4 ? luaFloatText(v) : luaDoubleText(v),
  ),
  _ => throw StateError('illegal constant $k'),
};
