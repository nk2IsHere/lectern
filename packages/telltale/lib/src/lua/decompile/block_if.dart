import 'block.dart';
import 'branch.dart';
import 'code.dart';
import 'decompiler.dart';
import 'expression.dart';
import 'output.dart';
import 'registers.dart';
import 'statement.dart';

class IfThenEndBlock extends ListBlock {
  IfThenEndBlock(LuaFn fn, this.branch, this.stack, this.r)
    : super(
        fn,
        branch.begin == branch.end ? branch.begin - 1 : branch.begin,
        branch.begin == branch.end ? branch.begin - 1 : branch.end,
      );
  final Branch branch;

  /// The conditions that were popped for this block, for an `and`/`or`
  /// value that it turns out to be.
  final List<Branch>? stack;
  final Registers r;

  @override
  bool get breakable => false;
  @override
  bool get isContainer => true;
  @override
  bool get isUnprotected => false;

  @override
  void print(Decompiler d, LuaOut out) {
    out.print('if ');
    branch.asExpression(r).print(d, out);
    out.print(' then');
    out.println();
    out.indent();
    printStmts(d, out, statements);
    out.dedent();
    out.print('end');
  }

  @override
  Operation? process(Decompiler d) {
    if (statements.length == 1) {
      final stmt = statements[0];
      final b = branch;
      if (stmt is Assignment && stmt.arity == 1 && b is TestNode) {
        final decl = r.declaration(b.test, b.line);
        if (decl != null && stmt.firstTarget.isDeclaration(decl)) {
          final expr = b.inverted
              ? BinaryExpr(
                  'or',
                  LocalExpr(decl),
                  stmt.firstValue,
                  precOr,
                  assocNone,
                )
              : BinaryExpr(
                  'and',
                  LocalExpr(decl),
                  stmt.firstValue,
                  precAnd,
                  assocNone,
                );
          return FnOperation(
            end - 1,
            (_, _) => Assignment.of(stmt.firstTarget, expr),
          );
        }
      }
    } else if (statements.isEmpty && stack != null) {
      var test = branch.register;
      if (test < 0) {
        for (var reg = 0; reg < r.registers; reg++) {
          if (r.updated(reg, branch.end - 1) >= branch.begin) {
            if (test >= 0) {
              test = -1;
              break;
            }
            test = reg;
          }
        }
      }
      if (test >= 0 && r.updated(test, branch.end - 1) >= branch.begin) {
        final right = r.value(test, branch.end);
        final setb = d.popSetCondition(stack!, stack!.last.end, test);
        setb.useExpression(right);
        final testReg = test;
        return FnOperation(end - 1, (r, _) {
          r.setValue(testReg, branch.end - 1, setb.asExpression(r));
          return null;
        });
      }
    }
    return super.process(d);
  }
}

class IfThenElseBlock extends ListBlock {
  IfThenElseBlock(LuaFn fn, this.branch, this._loopback, this.emptyElse, this.r)
    : super(fn, branch.begin, branch.end);
  final Branch branch;
  final int _loopback;
  final bool emptyElse;
  final Registers r;

  @override
  bool get breakable => false;
  @override
  bool get isContainer => true;
  @override
  int get scopeEnd => end - 2;
  @override
  bool get isUnprotected => true;
  @override
  int get loopback => _loopback;

  @override
  void print(Decompiler d, LuaOut out) {
    out.print('if ');
    branch.asExpression(r).print(d, out);
    out.print(' then');
    out.println();
    out.indent();
    // The jump over the else part of an empty then part reads as a break.
    if (statements.length == 1) {
      final s = statements[0];
      if (s is BreakBlock && s.target == _loopback) {
        out.dedent();
        return;
      }
    }
    printStmts(d, out, statements);
    out.dedent();
    if (emptyElse) {
      out.println('else');
      out.println('end');
    }
  }
}

class ElseEndBlock extends ListBlock {
  ElseEndBlock(super.fn, super.begin, super.end);

  @override
  bool get breakable => false;
  @override
  bool get isContainer => true;
  @override
  bool get isUnprotected => false;

  @override
  void print(Decompiler d, LuaOut out) {
    out.print('else');
    if (statements.length == 1 && statements[0] is IfThenEndBlock) {
      statements[0].print(d, out);
    } else if (statements.length == 2 &&
        statements[0] is IfThenElseBlock &&
        statements[1] is ElseEndBlock) {
      statements[0].print(d, out);
      statements[1].print(d, out);
    } else {
      out.println();
      out.indent();
      printStmts(d, out, statements);
      out.dedent();
      out.print('end');
    }
  }
}

/// A conditional assignment such as `x = a and b or c`.
class SetBlock extends Block {
  SetBlock(
    LuaFn fn,
    this.branch,
    this.target,
    int begin,
    int end,
    this._empty,
    this.r,
  ) : super(fn, begin == end ? begin - 1 : begin, end);
  final int target;
  final Branch branch;
  final Registers r;
  final bool _empty;
  Assignment? _assign;
  bool _final = false;

  @override
  void addStatement(Stmt statement) {
    if (!_final && statement is Assignment) {
      _assign = statement;
    } else if (statement is BooleanIndicator) {
      _final = true;
    }
  }

  @override
  bool get isUnprotected => false;
  @override
  bool get breakable => false;
  @override
  bool get isContainer => false;

  @override
  void print(Decompiler d, LuaOut out) {
    final a = _assign;
    if (a != null) {
      Assignment.of(a.firstTarget, branch.asExpression(r)).print(d, out);
    } else {
      out.print('-- unhandled set block');
      out.println();
    }
  }

  @override
  Operation? process(Decompiler d) {
    if (_empty) {
      branch.useExpression(r.expression(branch.setTarget, end));
      return RegisterSet(end - 1, branch.setTarget, branch.asExpression(r));
    }
    final a = _assign;
    if (a != null) {
      branch.useExpression(a.firstValue);
      final value = branch.asExpression(r);
      return FnOperation(
        end - 1,
        (_, _) => Assignment.of(a.firstTarget, value),
      );
    }
    return FnOperation(end - 1, (r, block) => _assignValue(d, r));
  }

  Stmt? _assignValue(Decompiler d, Registers r) {
    Expr? expr;
    for (var register = 0; register < r.registers; register++) {
      if (r.updated(register, branch.end - 1) == branch.end - 1) {
        expr = r.value(register, branch.end);
        break;
      }
    }
    final code = d.code;
    if (code.op(branch.end - 2) == Op.loadBool && code.c(branch.end - 2) != 0) {
      final t = code.a(branch.end - 2);
      if (code.op(branch.end - 3) == Op.jmp && code.sbx(branch.end - 3) == 2) {
        expr = r.value(t, branch.end - 2);
      } else {
        expr = r.value(t, branch.begin);
      }
      branch.useExpression(expr);
      if (r.isLocal(t, branch.end - 1)) {
        return Assignment.of(
          r.target(t, branch.end - 1),
          branch.asExpression(r),
        );
      }
      r.setValue(t, branch.end - 1, branch.asExpression(r));
    } else if (expr != null && target >= 0) {
      branch.useExpression(expr);
      if (r.isLocal(target, branch.end - 1)) {
        return Assignment.of(
          r.target(target, branch.end - 1),
          branch.asExpression(r),
        );
      }
      r.setValue(target, branch.end - 1, branch.asExpression(r));
    }
    // unluac prints a debug line to its output in the last case. The shipped
    // scripts do not reach it.
    return null;
  }
}
