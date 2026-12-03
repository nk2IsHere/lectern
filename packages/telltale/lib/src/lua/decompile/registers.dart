import 'code.dart';
import 'expression.dart';
import 'statement.dart';

/// A local variable over the lines [begin] to [end], both included.
class Declaration {
  Declaration(this.name, this.begin, this.end);
  final String name;
  final int begin, end;
  int register = 0;

  /// A hidden counter of a for loop.
  bool forLoop = false;

  /// A variable that a for loop declares.
  bool forLoopExplicit = false;
}

/// The value and the local of each register at each line.
class Registers {
  Registers(this.registers, this.length, List<Declaration> declList, this._fn)
    : _decls = List.generate(
        registers,
        (_) => List<Declaration?>.filled(length + 1, null),
      ),
      _values = List.generate(
        registers,
        (_) => List<Expr?>.filled(length + 1, null),
      ),
      _updated = List.generate(
        registers,
        (_) => List<int>.filled(length + 1, 0),
      ) {
    for (final decl in declList) {
      var register = 0;
      while (_decls[register][decl.begin] != null) {
        register++;
      }
      decl.register = register;
      for (var line = decl.begin; line <= decl.end; line++) {
        _decls[register][line] = decl;
      }
    }
    for (var register = 0; register < registers; register++) {
      _values[register][0] = nilExpr;
    }
  }

  final int registers, length;
  final LuaFn _fn;
  final List<List<Declaration?>> _decls;
  final List<List<Expr?>> _values;
  final List<List<int>> _updated;

  bool isAssignable(int register, int line) =>
      isLocal(register, line) && !_decls[register][line]!.forLoop;

  bool isLocal(int register, int line) =>
      register >= 0 && _decls[register][line] != null;

  bool _isNewLocal(int register, int line) {
    final d = _decls[register][line];
    return d != null && d.begin == line && !d.forLoop;
  }

  List<Declaration> newLocals(int line) => [
    for (var register = 0; register < registers; register++)
      if (_isNewLocal(register, line)) _decls[register][line]!,
  ];

  Declaration? declaration(int register, int line) => _decls[register][line];

  void startLine(int line) {
    for (var register = 0; register < registers; register++) {
      _values[register][line] = _values[register][line - 1];
      _updated[register][line] = _updated[register][line - 1];
    }
  }

  Expr expression(int register, int line) {
    if (isLocal(register, line - 1)) {
      return LocalExpr(_decls[register][line - 1]!);
    }
    return _values[register][line - 1]!;
  }

  /// The expression of an RK operand, a constant from 256 up.
  Expr kExpression(int rk, int line) =>
      rk >= 256 ? constantExpr(_fn, rk - 256) : expression(rk, line);

  Expr value(int register, int line) => _values[register][line - 1]!;

  int updated(int register, int line) => _updated[register][line];

  void setValue(int register, int line, Expr expression) {
    _values[register][line] = expression;
    _updated[register][line] = line;
  }

  Target target(int register, int line) {
    if (!isLocal(register, line)) {
      throw StateError('no local in register $register at line $line');
    }
    return VariableTarget(_decls[register][line]!);
  }

  void setInternalLoopVariable(int register, int begin, int end) {
    var decl = declaration(register, begin);
    if (decl == null) {
      decl = Declaration('_FOR_', begin, end)..register = register;
      _place(decl, register, begin, end);
    }
    decl.forLoop = true;
  }

  void setExplicitLoopVariable(int register, int begin, int end) {
    var decl = declaration(register, begin);
    if (decl == null) {
      decl = Declaration('_FORV_${register}_', begin, end)..register = register;
      _place(decl, register, begin, end);
    }
    decl.forLoopExplicit = true;
  }

  void _place(Declaration decl, int register, int begin, int end) {
    for (var line = begin; line <= end; line++) {
      _decls[register][line] = decl;
    }
  }
}

ConstExpr constantExpr(LuaFn fn, int index) =>
    ConstExpr(fn.constants[index], index);

/// The names of a function's upvalues. A missing name is taken from the
/// local or upvalue of the enclosing function that it captures.
class Upvalues {
  Upvalues(this._fn, List<Declaration>? parentDecls, int line) {
    final ups = _fn.proto.upvalues;
    for (var i = 0; i < ups.length; i++) {
      if (_fn.upvalueNames[i].isNotEmpty) continue;
      final up = ups[i];
      if (up.inStack) {
        for (final decl in parentDecls ?? const <Declaration>[]) {
          if (decl.register == up.index &&
              line >= decl.begin &&
              line < decl.end) {
            _fn.upvalueNames[i] = decl.name;
            break;
          }
        }
      } else {
        final parentNames = _fn.parent!.upvalueNames;
        if (up.index < parentNames.length) {
          _fn.upvalueNames[i] = parentNames[up.index];
        }
      }
    }
  }

  final LuaFn _fn;

  String name(int index) {
    if (index < _fn.upvalueNames.length && _fn.upvalueNames[index].isNotEmpty) {
      return _fn.upvalueNames[index];
    }
    return '_UPVALUE${index}_';
  }

  UpvalueExpr expression(int index) => UpvalueExpr(name(index));
}
