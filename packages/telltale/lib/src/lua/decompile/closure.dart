import 'code.dart';
import 'decompiler.dart';
import 'expression.dart';
import 'output.dart';
import 'statement.dart';

/// A function made by `CLOSURE`, decompiled each time it is printed.
class ClosureExpr extends Expr {
  ClosureExpr(this.fn, this.upvalueLine) : super(precAtomic);
  final LuaFn fn;

  /// The line after the `CLOSURE`, where its captured locals are read.
  final int upvalueLine;

  @override
  int get constantIndex => -1;
  @override
  bool get isClosure => true;
  @override
  bool get isUngrouped => true;
  @override
  int get closureUpvalueLine => upvalueLine;

  @override
  bool isUpvalueOf(int register) =>
      fn.proto.upvalues.any((u) => u.inStack && u.index == register);

  @override
  void print(Decompiler d, LuaOut out) {
    final inner = Decompiler(fn, d.declList, upvalueLine);
    out.print('function');
    _printMain(out, inner, includeFirst: true);
  }

  @override
  void printClosure(Decompiler d, LuaOut out, Target name) {
    final inner = Decompiler(fn, d.declList, upvalueLine);
    out.print('function ');
    if (fn.numParams >= 1 &&
        inner.declList[0].name == 'self' &&
        name is TableTarget) {
      name.printMethod(d, out);
      _printMain(out, inner, includeFirst: false);
    } else {
      name.print(d, out);
      _printMain(out, inner, includeFirst: true);
    }
  }

  void _printMain(LuaOut out, Decompiler d, {required bool includeFirst}) {
    out.print('(');
    final start = includeFirst ? 0 : 1;
    final names = [
      for (var i = start; i < fn.numParams; i++) d.declList[i].name,
    ];
    if (fn.isVararg) names.add('...');
    out.print(names.join(', '));
    out.print(')');
    out.println();
    out.indent();
    d.decompile();
    d.print(out);
    out.dedent();
    out.print('end');
  }
}
