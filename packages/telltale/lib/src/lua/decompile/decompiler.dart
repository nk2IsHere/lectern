import 'block.dart';
import 'branch.dart';
import 'closure.dart';
import 'code.dart';
import 'constant.dart';
import 'expression.dart';
import 'output.dart';
import 'registers.dart';
import 'statement.dart';

part 'conditions.dart';
part 'control_flow.dart';

/// Decompiles one function of a Lua 5.2 chunk by unluac 1.2.2's method. The
/// blocks of the control flow come first, then the instructions in order
/// become statements of those blocks. [SRC unluac 1b2bfed]
class Decompiler {
  Decompiler(this.fn, [List<Declaration>? parentDecls, int line = -1])
    : code = fn.code,
      _length = fn.code.length,
      _registers = fn.maxStack {
    if (fn.stripped) {
      throw UnsupportedError('a function without debug info');
    }
    final locals = fn.proto.locals;
    declList = locals.length >= fn.numParams
        ? [for (final l in locals) Declaration(l.name, l.startPc, l.endPc)]
        : [
            for (var i = 0; i < fn.numParams; i++)
              Declaration('_ARG_${i}_', 0, _length - 1),
          ];
    _upvalues = Upvalues(fn, parentDecls, line);
  }

  final LuaFn fn;
  final Code code;
  final int _length, _registers;
  late final List<Declaration> declList;
  late final Upvalues _upvalues;
  late final Registers _r;
  late final Block _outer;
  List<Block> _blocks = [];

  /// Lines handled out of order, which the pass in order passes over.
  List<bool> _skip = const [];

  /// Targets of backward jumps, which start a statement.
  List<bool> _reverseTarget = const [];

  /// The conditions that the condition being popped consumed.
  List<Branch>? _backup;

  void decompile() {
    _r = Registers(_registers, _length, declList, fn);
    _findReverseTargets();
    _handleBranches(true);
    _outer = _handleBranches(false);
    _processSequence(1, _length);
  }

  void print(LuaOut out) {
    _printInitialDeclares(out);
    _outer.print(this, out);
  }

  void _printInitialDeclares(LuaOut out) {
    final names = [
      for (
        var i = fn.numParams + (fn.isVararg ? 1 : 0);
        i < declList.length;
        i++
      )
        if (declList[i].begin == 0) declList[i].name,
    ];
    if (names.isNotEmpty) out.println('local ${names.join(', ')}');
  }

  static int _fb2int(int fb) {
    final exponent = (fb >> 3) & 0x1f;
    return exponent == 0 ? fb : ((fb & 7) + 8) << (exponent - 1);
  }

  List<Expr> _registerRange(int from, int to, int line) => [
    for (var reg = from; reg <= to; reg++) _r.expression(reg, line),
  ];

  List<Operation> _processLine(int line) {
    final ops = <Operation>[];
    final a = code.a(line), bx = code.bx(line);
    var b = code.b(line), c = code.c(line);
    final r = _r;
    void set(int reg, Expr e) => ops.add(RegisterSet(line, reg, e));
    switch (code.op(line)) {
      case Op.move:
        set(a, r.expression(b, line));
      case Op.loadK:
        set(a, constantExpr(fn, bx));
      case Op.loadBool:
        set(a, ConstExpr(Constant.boolean(b != 0), -1));
      case Op.loadNil:
        for (var reg = a; reg <= a + b; reg++) {
          set(reg, nilExpr);
        }
      case Op.getUpval:
        set(a, _upvalues.expression(b));
      case Op.getTabUp:
        set(a, IndexExpr(_upvalues.expression(b), r.kExpression(c, line)));
      case Op.getTable:
        set(a, IndexExpr(r.expression(b, line), r.kExpression(c, line)));
      case Op.setUpval:
        final target = UpvalueTarget(_upvalues.name(b));
        final value = r.expression(a, line);
        ops.add(FnOperation(line, (_, _) => Assignment.of(target, value)));
      case Op.setTabUp:
        ops.add(
          TableSet(
            line,
            _upvalues.expression(a),
            r.kExpression(b, line),
            r.kExpression(c, line),
            isTable: true,
            timestamp: line,
          ),
        );
      case Op.setTable:
        ops.add(
          TableSet(
            line,
            r.expression(a, line),
            r.kExpression(b, line),
            r.kExpression(c, line),
            isTable: true,
            timestamp: line,
          ),
        );
      case Op.newTable:
        set(a, TableLiteralExpr(_fb2int(b), _fb2int(c)));
      case Op.self:
        // The same object in both registers marks the call as a method call.
        final common = r.expression(b, line);
        set(a + 1, common);
        set(a, IndexExpr(common, r.kExpression(c, line)));
      case Op.add || Op.sub || Op.mul || Op.div || Op.mod || Op.pow:
        set(
          a,
          arithmetic(
            code.op(line),
            r.kExpression(b, line),
            r.kExpression(c, line),
          ),
        );
      case Op.unm:
        set(a, UnaryExpr('-', r.expression(b, line)));
      case Op.not:
        set(a, UnaryExpr('not ', r.expression(b, line)));
      case Op.len:
        set(a, UnaryExpr('#', r.expression(b, line)));
      case Op.concat:
        var value = r.expression(c, line);
        while (c-- > b) {
          value = BinaryExpr.concat(r.expression(c, line), value);
        }
        set(a, value);
      case Op.jmp || Op.eq || Op.lt || Op.le || Op.test || Op.testSet:
        break;
      case Op.call:
        final multiple = c >= 3 || c == 0;
        if (b == 0) b = _registers - a;
        if (c == 0) c = _registers - a + 1;
        final call = CallExpr(
          r.expression(a, line),
          _registerRange(a + 1, a + b - 1, line),
          multiple: multiple,
        );
        if (c == 1) {
          ops.add(FnOperation(line, (_, _) => CallStmt(call)));
        } else if (c == 2 && !multiple) {
          set(a, call);
        } else {
          for (var reg = a; reg <= a + c - 2; reg++) {
            set(reg, call);
          }
        }
      case Op.tailCall:
        if (b == 0) b = _registers - a;
        final call = CallExpr(
          r.expression(a, line),
          _registerRange(a + 1, a + b - 1, line),
          multiple: true,
        );
        ops.add(FnOperation(line, (_, _) => ReturnStmt([call])));
        _skip[line + 1] = true;
      case Op.ret:
        if (b == 0) b = _registers - a + 1;
        final values = _registerRange(a, a + b - 2, line);
        ops.add(FnOperation(line, (_, _) => ReturnStmt(values)));
      case Op.forLoop || Op.forPrep || Op.tforCall || Op.tforLoop:
        break;
      case Op.setList:
        if (c == 0) {
          c = code.codepoint(line + 1);
          _skip[line + 1] = true;
        }
        if (b == 0) b = _registers - a - 1;
        final table = r.value(a, line);
        for (var i = 1; i <= b; i++) {
          ops.add(
            TableSet(
              line,
              table,
              ConstExpr(Constant.integer((c - 1) * 50 + i), -1),
              r.expression(a + i, line),
              isTable: false,
              timestamp: r.updated(a + i, line),
            ),
          );
        }
      case Op.closure:
        set(a, ClosureExpr(fn.children[bx], line + 1));
      case Op.vararg:
        if (b == 1) throw StateError('VARARG with B 1');
        final value = VarargExpr(multiple: b != 2);
        if (b == 0) b = _registers - a + 1;
        for (var reg = a; reg <= a + b - 2; reg++) {
          set(reg, value);
        }
      case Op.loadKx || Op.extraArg:
        throw StateError('illegal instruction ${code.op(line)}');
    }
    return ops;
  }

  Assignment? _processOperation(
    Operation operation,
    int line,
    int nextLine,
    Block block,
  ) {
    final stmt = operation.process(_r, block);
    if (stmt == null) return null;
    Assignment? assign;
    var wasMultiple = false;
    if (stmt is Assignment) {
      assign = stmt;
      if (!assign.firstValue.isMultiple) {
        block.addStatement(stmt);
      } else {
        wasMultiple = true;
      }
    } else {
      block.addStatement(stmt);
    }
    if (assign != null) {
      while (nextLine < block.end && _isMoveIntoTarget(nextLine)) {
        final target = _moveIntoTarget(nextLine, line + 1);
        final value = _moveIntoValue(nextLine, line + 1);
        assign.addFirst(target, value);
        _skip[nextLine] = true;
        nextLine++;
      }
      if (wasMultiple && !assign.firstValue.isMultiple) {
        block.addStatement(stmt);
      }
    }
    return assign;
  }

  Assignment _declareAll(List<Declaration> locals, int line) {
    final assign = Assignment()..declare(locals[0].begin);
    for (final decl in locals) {
      assign.addLast(VariableTarget(decl), _r.value(decl.register, line));
    }
    return assign;
  }

  void _processSequence(int begin, int end) {
    var blockIndex = 1;
    final blockStack = <Block>[_blocks[0]];
    _skip = List.filled(end + 1, false);
    for (var line = begin; line <= end; line++) {
      Operation? handler;
      while (blockStack.last.end <= line) {
        handler = blockStack.removeLast().process(this);
        if (handler != null) break;
      }
      if (handler == null) {
        while (blockIndex < _blocks.length &&
            _blocks[blockIndex].begin <= line) {
          blockStack.add(_blocks[blockIndex++]);
        }
      }
      final block = blockStack.last;
      _r.startLine(line);
      if (_skip[line]) {
        final locals = _r.newLocals(line);
        if (locals.isNotEmpty) block.addStatement(_declareAll(locals, line));
        continue;
      }
      final operations = _processLine(line);
      final locals = _r.newLocals(handler == null ? line : line - 1);
      Assignment? assign;
      if (handler != null) {
        assign = _processOperation(handler, line, line, block);
      } else if (code.op(line) == Op.loadNil) {
        assign = Assignment();
        var count = 0;
        for (final op in operations) {
          final set = op as RegisterSet;
          op.process(_r, block);
          if (_r.isAssignable(set.register, set.line)) {
            assign.addLast(_r.target(set.register, set.line), set.value);
            count++;
          }
        }
        if (count > 0) block.addStatement(assign);
      } else {
        for (final op in operations) {
          assign = _processOperation(op, line, line + 1, block) ?? assign;
        }
        if (assign != null && assign.firstValue.isMultiple) {
          block.addStatement(assign);
        }
      }
      if (assign != null && locals.isNotEmpty) {
        assign.declare(locals[0].begin);
        for (final decl in locals) {
          assign.addLast(
            VariableTarget(decl),
            _r.value(decl.register, line + 1),
          );
        }
      }
      if (handler == null &&
          assign == null &&
          locals.isNotEmpty &&
          code.op(line) != Op.forPrep &&
          (code.op(line) != Op.jmp ||
              code.op(line + 1 + code.sbx(line)) != Op.tforCall)) {
        block.addStatement(_declareAll(locals, line));
      }
      if (handler != null) line--;
    }
  }

  bool _isMoveIntoTarget(int line) => switch (code.op(line)) {
    Op.move =>
      _r.isAssignable(code.a(line), line) && !_r.isLocal(code.b(line), line),
    Op.setUpval => !_r.isLocal(code.a(line), line),
    Op.setTable ||
    Op.setTabUp => code.c(line) < 256 && !_r.isLocal(code.c(line), line),
    _ => false,
  };

  Target _moveIntoTarget(int line, int previous) => switch (code.op(line)) {
    Op.move => _r.target(code.a(line), line),
    Op.setUpval => UpvalueTarget(_upvalues.name(code.b(line))),
    Op.setTable => TableTarget(
      _r.expression(code.a(line), previous),
      _r.kExpression(code.b(line), previous),
    ),
    Op.setTabUp => TableTarget(
      _upvalues.expression(code.a(line)),
      _r.kExpression(code.b(line), previous),
    ),
    _ => throw StateError('not a move'),
  };

  Expr _moveIntoValue(int line, int previous) => switch (code.op(line)) {
    Op.move => _r.value(code.b(line), previous),
    Op.setUpval => _r.expression(code.a(line), previous),
    Op.setTable || Op.setTabUp =>
      code.c(line) >= 256
          ? throw StateError('constant move')
          : _r.expression(code.c(line), previous),
    _ => throw StateError('not a move'),
  };
}
