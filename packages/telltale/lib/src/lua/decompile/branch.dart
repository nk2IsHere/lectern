import 'constant.dart';
import 'expression.dart';
import 'registers.dart';

/// A condition of the control flow. The test at [line] goes on at
/// [begin] when it holds and jumps to [end] when it fails.
abstract class Branch {
  Branch(this.line, this.begin, this.end);
  final int line;
  int begin, end;
  bool isSet = false, isCompareSet = false;
  int setTarget = -1;

  Branch invert();

  /// The register that the condition tests, or -1.
  int get register;
  Expr asExpression(Registers r);
  void useExpression(Expr expression);
}

class AndBranch extends Branch {
  AndBranch(this.left, this.right) : super(right.line, right.begin, right.end);
  final Branch left, right;

  @override
  Branch invert() => OrBranch(left.invert(), right.invert());
  @override
  int get register {
    final l = left.register;
    return l == right.register ? l : -1;
  }

  @override
  Expr asExpression(Registers r) => BinaryExpr(
    'and',
    left.asExpression(r),
    right.asExpression(r),
    precAnd,
    assocNone,
  );
  @override
  void useExpression(Expr expression) {
    left.useExpression(expression);
    right.useExpression(expression);
  }
}

class OrBranch extends Branch {
  OrBranch(this.left, this.right) : super(right.line, right.begin, right.end);
  final Branch left, right;

  @override
  Branch invert() => AndBranch(left.invert(), right.invert());
  @override
  int get register {
    final l = left.register;
    return l == right.register ? l : -1;
  }

  @override
  Expr asExpression(Registers r) => BinaryExpr(
    'or',
    left.asExpression(r),
    right.asExpression(r),
    precOr,
    assocNone,
  );
  @override
  void useExpression(Expr expression) {
    left.useExpression(expression);
    right.useExpression(expression);
  }
}

/// The value assigned at the end of a conditional assignment.
class AssignNode extends Branch {
  AssignNode(super.line, super.begin, super.end);
  Expr? _expression;

  @override
  Branch invert() => throw StateError('assign node');
  @override
  int get register => throw StateError('assign node');
  @override
  Expr asExpression(Registers r) => _expression!;
  @override
  void useExpression(Expr expression) => _expression = expression;
}

/// EQ, LT or LE of two RK operands.
class CompareNode extends Branch {
  CompareNode(
    this.kind,
    this.left,
    this.right,
    this.inverted,
    super.line,
    super.begin,
    super.end,
  );
  final String kind;
  final int left, right;
  final bool inverted;

  @override
  Branch invert() =>
      CompareNode(kind, left, right, !inverted, line, end, begin);
  @override
  int get register => -1;

  @override
  Expr asExpression(Registers r) {
    final l = r.kExpression(left, line), rr = r.kExpression(right, line);
    if (kind == '==') {
      return BinaryExpr(inverted ? '~=' : '==', l, rr, precCompare, assocLeft);
    }
    final bool transpose;
    if (!l.isConstant && !rr.isConstant) {
      transpose = r.updated(left, line) > r.updated(right, line);
    } else {
      transpose = rr.constantIndex < l.constantIndex;
    }
    final op = !transpose ? kind : (kind == '<' ? '>' : '>=');
    Expr e = BinaryExpr(
      op,
      transpose ? rr : l,
      transpose ? l : rr,
      precCompare,
      assocLeft,
    );
    if (inverted) e = UnaryExpr('not ', e);
    return e;
  }

  @override
  void useExpression(Expr expression) {}
}

class NotBranch extends Branch {
  NotBranch(this.branch) : super(branch.line, branch.begin, branch.end);
  final Branch branch;

  @override
  Branch invert() => branch;
  @override
  int get register => branch.register;
  @override
  Expr asExpression(Registers r) => UnaryExpr('not ', branch.asExpression(r));
  @override
  void useExpression(Expr expression) {}
}

class TestNode extends Branch {
  TestNode(this.test, this.inverted, super.line, super.begin, super.end);
  final int test;
  final bool inverted;

  @override
  Branch invert() => TestNode(test, !inverted, line, end, begin);
  @override
  int get register => test;
  @override
  Expr asExpression(Registers r) =>
      inverted ? NotBranch(invert()).asExpression(r) : r.expression(test, line);
  @override
  void useExpression(Expr expression) {}
}

class TestSetNode extends Branch {
  TestSetNode(
    int target,
    this.test,
    this.inverted,
    super.line,
    super.begin,
    super.end,
  ) {
    setTarget = target;
  }
  final int test;
  final bool inverted;

  @override
  Branch invert() => TestSetNode(setTarget, test, !inverted, line, end, begin);
  @override
  int get register => setTarget;
  @override
  Expr asExpression(Registers r) => r.expression(test, line);
  @override
  void useExpression(Expr expression) {}
}

/// The constant of a `LOADBOOL` reached by a jump.
class TrueNode extends Branch {
  TrueNode(this.reg, this.inverted, super.line, super.begin, super.end) {
    setTarget = reg;
  }
  final int reg;
  final bool inverted;

  @override
  Branch invert() => TrueNode(reg, !inverted, line, end, begin);
  @override
  int get register => reg;
  @override
  Expr asExpression(Registers r) => ConstExpr(Constant.boolean(inverted), -1);
  @override
  void useExpression(Expr expression) {}
}
