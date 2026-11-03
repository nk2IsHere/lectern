import 'dart:typed_data';

import 'package:mcsm_convert/mcsm_convert.dart';

/// A test-only DXBC writer: operand and instruction tokens in the layout of
/// d3d11TokenizedProgramFormat.hpp, wrapped in a container with signatures.
class Asm {
  Asm(this.stage);
  final DxStage stage;
  final _toks = <int>[];
  final inputs = <(String, int, int, int, int)>[]; // name, sv, type, reg, mask
  final outputs = <(String, int, int, int, int)>[];

  static const _sel = {'x': 0, 'y': 1, 'z': 2, 'w': 3};

  static int _maskOf(String m) =>
      m.split('').fold(0, (a, c) => a | 1 << _sel[c]!);

  /// A destination register with a write mask.
  static List<int> dst(int type, List<int> idx, [String mask = 'xyzw']) => [
    2 | 0 << 2 | _maskOf(mask) << 4 | type << 12 | idx.length << 20,
    ...idx,
  ];

  /// A source register with a swizzle and optional modifiers.
  static List<int> src(
    int type,
    List<int> idx, [
    String swz = 'xyzw',
    bool neg = false,
    bool abs = false,
  ]) {
    final s = swz.padRight(4, swz[swz.length - 1]).split('');
    var tok = 2 | 1 << 2 | type << 12 | idx.length << 20;
    for (var k = 0; k < 4; k++) {
      tok |= _sel[s[k]]! << (4 + 2 * k);
    }
    final mod = (neg ? 1 : 0) | (abs ? 2 : 0);
    if (mod != 0) return [tok | 1 << 31, 1 | mod << 6, ...idx];
    return [tok, ...idx];
  }

  /// A select-1 source (one component).
  static List<int> sel1(int type, List<int> idx, String c) => [
    2 | 2 << 2 | _sel[c]! << 4 | type << 12 | idx.length << 20,
    ...idx,
  ];

  /// A cb operand indexed by a register component plus an offset.
  static List<int> cbRel(int slot, int row, int reg, String c) => [
    2 | 1 << 2 | 0xe4 << 4 | DxReg.constantBuffer << 12 | 2 << 20 | 3 << 25,
    slot,
    row,
    ...sel1(DxReg.temp, [reg], c),
  ];

  static List<int> r(int n, [String mask = 'xyzw']) =>
      dst(DxReg.temp, [n], mask);
  static List<int> rs(
    int n, [
    String swz = 'xyzw',
    bool neg = false,
    bool abs = false,
  ]) => src(DxReg.temp, [n], swz, neg, abs);
  static List<int> o(int n, [String mask = 'xyzw']) =>
      dst(DxReg.output, [n], mask);
  static List<int> v(int n, [String swz = 'xyzw']) =>
      src(DxReg.input, [n], swz);
  static List<int> t(int n, [String swz = 'xyzw']) =>
      src(DxReg.resource, [n], swz);
  static List<int> s(int n) => [DxReg.sampler << 12 | 1 << 20, n];
  static List<int> u(int n, [String mask = 'xyzw']) =>
      dst(DxReg.uav, [n], mask);
  static List<int> g(int n, [String mask = 'xyzw']) =>
      dst(DxReg.tgsm, [n], mask);
  static List<int> cb(int slot, int row, [String swz = 'xyzw']) =>
      src(DxReg.constantBuffer, [slot, row], swz);
  static List<int> get nul => [DxReg.nullReg << 12];

  /// Four 32-bit immediates.
  static List<int> l(List<int> bits) => [2 | DxReg.imm32 << 12, ...bits];
  static List<int> l1(int bits) => [1 | DxReg.imm32 << 12, bits];
  static int f(double x) => (ByteData(4)..setFloat32(0, x)).getUint32(0);
  static List<int> lf(List<double> x) => l([for (final v in x) f(v)]);

  /// One instruction: [ctrl] lands in bits 11–23, [ext] are extended tokens.
  void ins(
    int op,
    List<List<int>> operands, {
    int ctrl = 0,
    bool sat = false,
    List<int> ext = const [],
  }) {
    final body = [for (final o in operands) ...o];
    final len = 1 + ext.length + body.length;
    // customdata keeps its class in bits 11–31; its length is the next word.
    var tok = op == DxOp.customdata
        ? op | ctrl << 11
        : op | ctrl << 11 | len << 24 | (sat ? 1 << 13 : 0);
    if (ext.isNotEmpty) tok |= 1 << 31;
    _toks
      ..add(tok)
      ..addAll(ext)
      ..addAll(body);
  }

  void dclTemps(int n) => ins(DxOp.dclTemps, [
    [n],
  ]);
  void dclCb(int slot, int rows) => ins(DxOp.dclConstantbuffer, [
    [2 | DxReg.constantBuffer << 12 | 2 << 20, slot, rows],
  ]);
  void dclSampler(int n, [int mode = 0]) =>
      ins(DxOp.dclSampler, [s(n)], ctrl: mode);

  /// A texture of dimension [dim] with return type [ret] (5 float, 4 uint).
  void dclResource(int n, int dim, [int ret = 5]) => ins(DxOp.dclResource, [
    [DxReg.resource << 12 | 1 << 20, n],
    [ret * 0x1111],
  ], ctrl: dim);
  void dclInputPs(int reg, String mask, [int interp = 2]) =>
      ins(DxOp.dclInputPs, [
        dst(DxReg.input, [reg], mask),
      ], ctrl: interp);
  void dclOutput(int reg, [String mask = 'xyzw']) =>
      ins(DxOp.dclOutput, [o(reg, mask)]);

  void input(
    String name,
    int reg, {
    int sv = 0,
    int type = 3,
    int mask = 0xf,
  }) => inputs.add((name, sv, type, reg, mask));
  void output(
    String name,
    int reg, {
    int sv = 0,
    int type = 3,
    int mask = 0xf,
  }) => outputs.add((name, sv, type, reg, mask));

  Uint8List build() {
    final version = stage.index << 16 | 5 << 4;
    final shex = [version, _toks.length + 2, ..._toks];
    final chunks = {
      'ISGN': _sig(inputs),
      'OSGN': _sig(outputs),
      'SHEX': Uint8List.view(Uint32List.fromList(shex).buffer),
    };
    final b = BytesBuilder();
    final head = 32 + 4 * chunks.length;
    var at = head;
    final offs = <int>[];
    for (final c in chunks.values) {
      offs.add(at);
      at += 8 + c.length;
    }
    b.add('DXBC'.codeUnits);
    b.add(Uint8List(16));
    b.add(_u32s([1, at, chunks.length, ...offs]));
    for (final MapEntry(key: tag, value: c) in chunks.entries) {
      b.add(tag.codeUnits);
      b.add(_u32s([c.length]));
      b.add(c);
    }
    return b.takeBytes();
  }

  static Uint8List _u32s(List<int> v) =>
      Uint8List.view(Uint32List.fromList(v).buffer);

  static Uint8List _sig(List<(String, int, int, int, int)> els) {
    final names = BytesBuilder();
    final nameAt = <int>[];
    final fixed = 8 + 24 * els.length;
    for (final e in els) {
      nameAt.add(fixed + names.length);
      names.add([...e.$1.codeUnits, 0]);
    }
    final b = BytesBuilder()..add(_u32s([els.length, 8]));
    for (var k = 0; k < els.length; k++) {
      final (_, sv, type, reg, mask) = els[k];
      b.add(_u32s([nameAt[k], 0, sv, type, reg]));
      b.add([mask, mask, 0, 0]);
    }
    b.add(names.takeBytes());
    while (b.length % 4 != 0) {
      b.addByte(0);
    }
    return b.takeBytes();
  }
}
