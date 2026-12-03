import 'dart:convert';
import 'dart:typed_data';

import '../errors.dart';

/// Lua 5.2 binary chunks as shipped by MCSM (4-byte float lua_Number). The
/// loader follows the 5.2 lundump layout; see docs/formats/lua-and-resdesc.md.
class LuaChunkHeader {
  const LuaChunkHeader(
    this.version,
    this.format,
    this.intSize,
    this.sizeTSize,
    this.instructionSize,
    this.numberSize,
    this.integralNumbers,
  );
  final int version, format, intSize, sizeTSize, instructionSize, numberSize;
  final bool integralNumbers;
}

class LuaUpvalDesc {
  const LuaUpvalDesc(this.inStack, this.index);
  final bool inStack;
  final int index;
}

class LuaLocal {
  const LuaLocal(this.name, this.startPc, this.endPc);
  final String name;
  final int startPc, endPc;
}

class LuaProto {
  LuaProto({
    required this.lineDefined,
    required this.lastLineDefined,
    required this.numParams,
    required this.isVararg,
    required this.maxStackSize,
    required this.code,
    required this.constants,
    required this.protos,
    required this.upvalues,
    required this.sourceName,
    required this.lineInfo,
    required this.locals,
    required this.upvalueNames,
  });
  final int lineDefined, lastLineDefined, numParams, maxStackSize;
  final bool isVararg;
  final List<int> code;

  /// null, bool, double (or int for integral-number chunks), String.
  final List<Object?> constants;
  final List<LuaProto> protos;
  final List<LuaUpvalDesc> upvalues;
  final String? sourceName;
  final List<int> lineInfo;
  final List<LuaLocal> locals;
  final List<String> upvalueNames;

  /// The string constants that the source has as quoted literals, of this
  /// function in its constant table's order, then of each function inside it
  /// in the chunk's order, depth first. A constant that the code uses only as
  /// the key of a field or of a global whose name has the form of an
  /// identifier is left out. The source has such a constant as a bare name,
  /// such as `title` in `menu.title` or `{title = 1}`.
  Iterable<String> get literals sync* {
    final quoted = <int>{};
    final named = <int>{};
    void use(int rk, Set<int> into) {
      if (rk & 0x100 != 0) into.add(rk & 0xFF);
    }

    for (final i in code) {
      final op = i & 0x3F, c = (i >> 14) & 0x1FF, b = (i >> 23) & 0x1FF;
      switch (op) {
        // LOADK.
        case 1:
          quoted.add(i >>> 14);
        // GETTABUP, GETTABLE and SELF read R(B)[RK(C)].
        case 6 || 7 || 12:
          use(c, named);
        // SETTABUP and SETTABLE set R(A)[RK(B)] to RK(C).
        case 8 || 10:
          use(b, named);
          use(c, quoted);
        // ADD to POW, EQ, LT and LE take RK(B) and RK(C) as values.
        case >= 13 && <= 18 || >= 24 && <= 26:
          use(b, quoted);
          use(c, quoted);
      }
    }
    // LOADKX takes its constant from the EXTRAARG after it.
    for (var pc = 0; pc + 1 < code.length; pc++) {
      if (code[pc] & 0x3F == 2) quoted.add(code[pc + 1] >>> 6);
    }
    for (final (k, v) in constants.indexed) {
      if (v is! String) continue;
      if (quoted.contains(k) || !named.contains(k) || !_isName(v)) yield v;
    }
    for (final p in protos) {
      yield* p.literals;
    }
  }
}

final _name = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');
const _reserved = {
  'and', 'break', 'do', 'else', 'elseif', 'end', 'false', 'for', //
  'function', 'goto', 'if', 'in', 'local', 'nil', 'not', 'or', 'repeat',
  'return', 'then', 'true', 'until', 'while',
};

/// [s] has the form of a Lua name that is not a reserved word.
bool _isName(String s) => _name.hasMatch(s) && !_reserved.contains(s);

class LuaChunk {
  LuaChunk._(this.header, this.main);
  final LuaChunkHeader header;
  final LuaProto main;

  /// Reads the chunk [bytes]. With [latin1], each byte of a string becomes
  /// one character, as a decompiler needs to print the bytes as they are.
  static LuaChunk parse(
    Uint8List bytes, {
    String source = '?',
    bool latin1 = false,
  }) {
    final r = _Reader(bytes, source)..byteChars = latin1;
    const sig = [0x1B, 0x4C, 0x75, 0x61];
    for (var i = 0; i < 4; i++) {
      if (r.u8() != sig[i]) {
        throw TelltaleFormatError(
          'not a Lua binary chunk',
          source: source,
          offset: 0,
        );
      }
    }
    final version = r.u8();
    if (version != 0x52) {
      throw TelltaleFormatError(
        'unsupported Lua version 0x${version.toRadixString(16)}',
        source: source,
        offset: 4,
      );
    }
    final format = r.u8();
    final little = r.u8() == 1;
    final h = LuaChunkHeader(
      version,
      format,
      r.u8(),
      r.u8(),
      r.u8(),
      r.u8(),
      r.u8() != 0,
    );
    if (format != 0 ||
        !little ||
        h.instructionSize != 4 ||
        ![4, 8].contains(h.intSize) ||
        ![4, 8].contains(h.sizeTSize) ||
        ![4, 8].contains(h.numberSize)) {
      throw TelltaleFormatError(
        'unsupported Lua chunk layout',
        source: source,
        offset: 5,
      );
    }
    const tail = [0x19, 0x93, 0x0D, 0x0A, 0x1A, 0x0A];
    for (final t in tail) {
      if (r.u8() != t) {
        throw TelltaleFormatError(
          'corrupt Lua header tail',
          source: source,
          offset: r.pos - 1,
        );
      }
    }
    r
      ..intSize = h.intSize
      ..sizeTSize = h.sizeTSize
      ..numberSize = h.numberSize
      ..integral = h.integralNumbers;
    final main = _function(r, null);
    if (r.pos != bytes.length) {
      throw TelltaleFormatError(
        '${bytes.length - r.pos} trailing bytes after Lua main function',
        source: source,
        offset: r.pos,
      );
    }
    return LuaChunk._(h, main);
  }

  static LuaProto _function(_Reader r, String? parentSource) {
    final lineDefined = r.int_();
    final lastLine = r.int_();
    final numParams = r.u8();
    final isVararg = r.u8() != 0;
    final maxStack = r.u8();
    final code = [for (var i = 0, n = r.count(4); i < n; i++) r.uint(4)];
    final constants = <Object?>[
      for (var i = 0, n = r.count(1); i < n; i++)
        switch (r.u8()) {
          0 => null,
          1 => r.u8() != 0,
          3 => r.number(),
          4 => r.string(),
          final t => throw TelltaleFormatError(
            'bad Lua constant type $t',
            source: r.source,
            offset: r.pos - 1,
          ),
        },
    ];
    final protos = [
      for (var i = 0, n = r.count(1); i < n; i++) _function(r, parentSource),
    ];
    final upvalues = [
      for (var i = 0, n = r.count(2); i < n; i++)
        LuaUpvalDesc(r.u8() != 0, r.u8()),
    ];
    final src = r.string() ?? parentSource;
    final lineInfo = [
      for (var i = 0, n = r.count(r.intSize); i < n; i++) r.int_(),
    ];
    final locals = [
      for (var i = 0, n = r.count(1); i < n; i++)
        LuaLocal(r.string() ?? '', r.int_(), r.int_()),
    ];
    final upNames = [
      for (var i = 0, n = r.count(1); i < n; i++) r.string() ?? '',
    ];
    return LuaProto(
      lineDefined: lineDefined,
      lastLineDefined: lastLine,
      numParams: numParams,
      isVararg: isVararg,
      maxStackSize: maxStack,
      code: code,
      constants: constants,
      protos: protos,
      upvalues: upvalues,
      sourceName: src,
      lineInfo: lineInfo,
      locals: locals,
      upvalueNames: upNames,
    );
  }
}

class _Reader {
  _Reader(this.b, this.source) : bd = ByteData.sublistView(b);
  final Uint8List b;
  final ByteData bd;
  final String source;
  int pos = 0;
  int intSize = 4, sizeTSize = 4, numberSize = 4;
  bool integral = false, byteChars = false;

  void need(int n) {
    if (n < 0 || pos + n > b.length) {
      throw TelltaleFormatError(
        'truncated Lua chunk',
        source: source,
        offset: pos,
      );
    }
  }

  int u8() {
    need(1);
    return b[pos++];
  }

  int uint(int size) {
    need(size);
    final v = size == 4
        ? bd.getUint32(pos, Endian.little)
        : bd.getUint64(pos, Endian.little);
    pos += size;
    return v;
  }

  int int_() {
    need(intSize);
    final v = intSize == 4
        ? bd.getInt32(pos, Endian.little)
        : bd.getInt64(pos, Endian.little);
    pos += intSize;
    return v;
  }

  /// A count followed by items of at least [minItemSize] bytes each; rejects absurd counts.
  int count(int minItemSize) {
    final n = int_();
    if (n < 0 || n * minItemSize > b.length - pos) {
      throw TelltaleFormatError(
        'bad Lua count $n',
        source: source,
        offset: pos - intSize,
      );
    }
    return n;
  }

  Object number() {
    need(numberSize);
    final Object v;
    if (integral) {
      v = numberSize == 4
          ? bd.getInt32(pos, Endian.little)
          : bd.getInt64(pos, Endian.little);
    } else {
      v = numberSize == 4
          ? bd.getFloat32(pos, Endian.little)
          : bd.getFloat64(pos, Endian.little);
    }
    pos += numberSize;
    return v;
  }

  String? string() {
    final n = uint(sizeTSize);
    if (n == 0) return null;
    need(n);
    final raw = b.sublist(pos, pos + n - 1);
    pos += n;
    if (byteChars) return String.fromCharCodes(raw);
    try {
      return utf8.decode(raw);
    } on FormatException {
      return latin1.decode(raw);
    }
  }
}
