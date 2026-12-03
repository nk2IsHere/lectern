import 'branch.dart';
import 'code.dart';
import 'decompiler.dart';
import 'output.dart';
import 'registers.dart';
import 'statement.dart';

export 'block_if.dart';

/// A block of the control flow over the lines [begin] up to [end], [end]
/// excluded.
abstract class Block extends Stmt {
  Block(this.fn, this.begin, this.end);
  final LuaFn fn;
  int begin, end;

  void addStatement(Stmt statement);

  bool containsBlock(Block b) => begin <= b.begin && end >= b.end;
  bool contains(int line) => begin <= line && line < end;
  int get scopeEnd => end - 1;

  /// Ends in a jump, which a jump to the block's end inside is redirected to.
  bool get isUnprotected;
  int get loopback => throw StateError('no loopback');
  bool get breakable;
  bool get isContainer;

  /// Orders by begin, then the longer first, then a container first.
  int compareTo(Block b) {
    if (begin != b.begin) return begin < b.begin ? -1 : 1;
    if (end != b.end) return end < b.end ? 1 : -1;
    if (isContainer != b.isContainer) return isContainer ? -1 : 1;
    return 0;
  }

  /// The operation that the block's end applies. By default it gives the
  /// block itself as a statement.
  Operation? process(Decompiler d) => FnOperation(end - 1, (_, _) => this);
}

/// A block that keeps its statements.
abstract class ListBlock extends Block {
  ListBlock(super.fn, super.begin, super.end);
  final List<Stmt> statements = [];
  @override
  void addStatement(Stmt statement) => statements.add(statement);
}

class OuterBlock extends ListBlock {
  OuterBlock(LuaFn fn, int length) : super(fn, 0, length + 1);

  @override
  bool get breakable => false;
  @override
  bool get isContainer => true;
  @override
  bool get isUnprotected => false;

  @override
  void print(Decompiler d, LuaOut out) {
    // The compiler's own final return is left out.
    if (statements.isEmpty || statements.last is! ReturnStmt) {
      throw StateError('no final return');
    }
    statements.removeLast();
    printStmts(d, out, statements);
  }
}

class AlwaysLoop extends ListBlock {
  AlwaysLoop(super.fn, super.begin, super.end);

  @override
  int get scopeEnd => end - 2;
  @override
  bool get breakable => true;
  @override
  bool get isContainer => true;
  @override
  bool get isUnprotected => true;
  @override
  int get loopback => begin;

  @override
  void print(Decompiler d, LuaOut out) {
    out.println('while true do');
    out.indent();
    printStmts(d, out, statements);
    out.dedent();
    out.print('end');
  }
}

class DoEndBlock extends ListBlock {
  DoEndBlock(super.fn, super.begin, super.end);

  @override
  bool get breakable => false;
  @override
  bool get isContainer => true;
  @override
  bool get isUnprotected => false;

  @override
  void print(Decompiler d, LuaOut out) {
    out.println('do');
    out.indent();
    printStmts(d, out, statements);
    out.dedent();
    out.print('end');
  }
}

class BreakBlock extends Block {
  BreakBlock(LuaFn fn, int line, this.target) : super(fn, line, line);
  final int target;

  @override
  void addStatement(Stmt statement) => throw StateError('break');
  @override
  bool get isContainer => false;
  @override
  bool get breakable => false;
  @override
  bool get isUnprotected => false;
  @override
  void print(Decompiler d, LuaOut out) => out.print('do break end');
  @override
  void printTail(Decompiler d, LuaOut out) => out.print('break');
}

/// The jump over the `LOADBOOL` pair of a boolean assignment.
class BooleanIndicator extends Block {
  BooleanIndicator(LuaFn fn, int line) : super(fn, line, line);

  @override
  void addStatement(Stmt statement) {}
  @override
  bool get isContainer => false;
  @override
  bool get isUnprotected => false;
  @override
  bool get breakable => false;
  @override
  void print(Decompiler d, LuaOut out) =>
      out.print('-- unhandled boolean indicator');
}

class ForBlock extends ListBlock {
  ForBlock(super.fn, super.begin, super.end, this.register, this.r);
  final int register;
  final Registers r;

  @override
  int get scopeEnd => end - 2;
  @override
  bool get breakable => true;
  @override
  bool get isContainer => true;
  @override
  bool get isUnprotected => false;

  @override
  void print(Decompiler d, LuaOut out) {
    out.print('for ');
    r.target(register + 3, begin - 1).print(d, out);
    out.print(' = ');
    r.value(register, begin - 1).print(d, out);
    out.print(', ');
    r.value(register + 1, begin - 1).print(d, out);
    final step = r.value(register + 2, begin - 1);
    if (!step.isInteger || step.asInteger != 1) {
      out.print(', ');
      step.print(d, out);
    }
    out.print(' do');
    out.println();
    out.indent();
    printStmts(d, out, statements);
    out.dedent();
    out.print('end');
  }
}

class TForBlock extends ListBlock {
  TForBlock(
    super.fn,
    super.begin,
    super.end,
    this.register,
    this.length,
    this.r,
  );
  final int register, length;
  final Registers r;

  @override
  int get scopeEnd => end - 3;
  @override
  bool get breakable => true;
  @override
  bool get isContainer => true;
  @override
  bool get isUnprotected => false;

  @override
  void print(Decompiler d, LuaOut out) {
    out.print('for ');
    r.target(register + 3, begin - 1).print(d, out);
    for (var r1 = register + 4; r1 <= register + 2 + length; r1++) {
      out.print(', ');
      r.target(r1, begin - 1).print(d, out);
    }
    out.print(' in ');
    var value = r.value(register, begin - 1);
    value.print(d, out);
    if (!value.isMultiple) {
      out.print(', ');
      value = r.value(register + 1, begin - 1);
      value.print(d, out);
      if (!value.isMultiple) {
        out.print(', ');
        r.value(register + 2, begin - 1).print(d, out);
      }
    }
    out.print(' do');
    out.println();
    out.indent();
    printStmts(d, out, statements);
    out.dedent();
    out.print('end');
  }
}

class WhileBlock extends ListBlock {
  WhileBlock(LuaFn fn, this.branch, this._loopback, this.r)
    : super(fn, branch.begin, branch.end);
  final Branch branch;
  final int _loopback;
  final Registers r;

  @override
  int get scopeEnd => end - 2;
  @override
  bool get breakable => true;
  @override
  bool get isContainer => true;
  @override
  bool get isUnprotected => true;
  @override
  int get loopback => _loopback;

  @override
  void print(Decompiler d, LuaOut out) {
    out.print('while ');
    branch.asExpression(r).print(d, out);
    out.print(' do');
    out.println();
    out.indent();
    printStmts(d, out, statements);
    out.dedent();
    out.print('end');
  }
}

class RepeatBlock extends ListBlock {
  RepeatBlock(LuaFn fn, this.branch, this.r)
    : super(fn, branch.end, branch.begin);
  final Branch branch;
  final Registers r;

  @override
  bool get breakable => true;
  @override
  bool get isContainer => true;
  @override
  bool get isUnprotected => false;

  @override
  void print(Decompiler d, LuaOut out) {
    out.print('repeat');
    out.println();
    out.indent();
    printStmts(d, out, statements);
    out.dedent();
    out.print('until ');
    branch.asExpression(r).print(d, out);
  }
}

/// A comparison whose boolean result goes into [target].
class CompareBlock extends Block {
  CompareBlock(super.fn, super.begin, super.end, this.target, this.branch);
  final int target;
  final Branch branch;

  @override
  bool get isContainer => false;
  @override
  bool get breakable => false;
  @override
  void addStatement(Stmt statement) {}
  @override
  bool get isUnprotected => false;
  @override
  void print(Decompiler d, LuaOut out) =>
      out.print('-- unhandled compare assign');

  @override
  Operation? process(Decompiler d) => FnOperation(
    end - 1,
    (r, block) =>
        RegisterSet(end - 1, target, branch.asExpression(r)).process(r, block),
  );
}
