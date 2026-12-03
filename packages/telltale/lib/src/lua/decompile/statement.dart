import 'block.dart';
import 'decompiler.dart';
import 'expression.dart';
import 'output.dart';
import 'registers.dart';

/// The left side of an assignment.
abstract class Target {
  void print(Decompiler d, LuaOut out);
  void printMethod(Decompiler d, LuaOut out) =>
      throw StateError('not a method name');
  bool isDeclaration(Declaration decl) => false;
  bool get isLocal => false;
  int get index => throw StateError('not a local');
  bool get isFunctionName => true;
  bool get beginsWithParen => false;
}

class VariableTarget extends Target {
  VariableTarget(this.decl);
  final Declaration decl;

  @override
  void print(Decompiler d, LuaOut out) => out.print(decl.name);
  @override
  bool isDeclaration(Declaration decl) => identical(this.decl, decl);
  @override
  bool get isLocal => true;
  @override
  int get index => decl.register;

  @override
  bool operator ==(Object other) =>
      other is VariableTarget && identical(decl, other.decl);
  @override
  int get hashCode => identityHashCode(decl);
}

class UpvalueTarget extends Target {
  UpvalueTarget(this.name);
  final String name;

  @override
  void print(Decompiler d, LuaOut out) => out.print(name);
}

class TableTarget extends Target {
  TableTarget(this.table, this.index_);
  final Expr table, index_;

  @override
  void print(Decompiler d, LuaOut out) =>
      IndexExpr(table, index_).print(d, out);

  @override
  void printMethod(Decompiler d, LuaOut out) {
    table.print(d, out);
    out.print(':${index_.asName}');
  }

  @override
  bool get isFunctionName => index_.isIdentifier && table.isDotChain;
  @override
  bool get beginsWithParen => table.isUngrouped || table.beginsWithParen;
}

/// A statement of the decompiled text.
abstract class Stmt {
  void print(Decompiler d, LuaOut out);

  /// Prints the statement as the last of its block.
  void printTail(Decompiler d, LuaOut out) => print(d, out);
  bool get beginsWithParen => false;
}

/// Prints [stmts] a line each. A statement that starts with a parenthesis
/// gets a semicolon before it.
void printStmts(Decompiler d, LuaOut out, List<Stmt> stmts) {
  for (var i = 0; i < stmts.length; i++) {
    final s = stmts[i];
    if (s.beginsWithParen) out.print(';');
    if (i + 1 == stmts.length) {
      s.printTail(d, out);
    } else {
      s.print(d, out);
    }
    if (s is! IfThenElseBlock) out.println();
  }
}

class Assignment extends Stmt {
  Assignment();
  Assignment.of(Target target, Expr value) {
    _targets.add(target);
    _values.add(value);
    _allNil = _allNil && value.isNil;
  }

  final List<Target> _targets = [];
  final List<Expr> _values = [];
  bool _allNil = true, _declare = false;
  int _declareStart = 0;

  @override
  bool get beginsWithParen => _targets[0].beginsWithParen;
  Target get firstTarget => _targets[0];
  Expr get firstValue => _values[0];
  int get arity => _targets.length;

  void addFirst(Target target, Expr value) {
    _targets.insert(0, target);
    _values.insert(0, value);
    _allNil = _allNil && value.isNil;
  }

  void addLast(Target target, Expr value) {
    final i = _targets.indexOf(target);
    if (i >= 0) {
      _targets.removeAt(i);
      value = _values.removeAt(i);
    }
    _targets.add(target);
    _values.add(value);
    _allNil = _allNil && value.isNil;
  }

  void declare(int start) {
    _declare = true;
    _declareStart = start;
  }

  @override
  void print(Decompiler d, LuaOut out) {
    if (_targets.isEmpty) return;
    if (_declare) out.print('local ');
    var sugar = false;
    if (_targets.length == 1 &&
        _values.length == 1 &&
        _values[0].isClosure &&
        _targets[0].isFunctionName) {
      final closure = _values[0];
      if (!_declare || _declareStart >= closure.closureUpvalueLine) {
        sugar = true;
      }
      if (_targets[0].isLocal && closure.isUpvalueOf(_targets[0].index)) {
        sugar = true;
      }
    }
    if (sugar) {
      _values[0].printClosure(d, out, _targets[0]);
      return;
    }
    _targets[0].print(d, out);
    for (var i = 1; i < _targets.length; i++) {
      out.print(', ');
      _targets[i].print(d, out);
    }
    if (!_declare || !_allNil) {
      out.print(' = ');
      printExprs(d, out, _values, linebreak: false, multiple: false);
    }
  }
}

class CallStmt extends Stmt {
  CallStmt(this.call);
  final CallExpr call;

  @override
  void print(Decompiler d, LuaOut out) => call.print(d, out);
  @override
  bool get beginsWithParen => call.beginsWithParen;
}

class ReturnStmt extends Stmt {
  ReturnStmt(this.values);
  final List<Expr> values;

  @override
  void print(Decompiler d, LuaOut out) {
    out.print('do ');
    printTail(d, out);
    out.print(' end');
  }

  @override
  void printTail(Decompiler d, LuaOut out) {
    out.print('return');
    if (values.isNotEmpty) {
      out.print(' ');
      printExprs(d, out, values, linebreak: false, multiple: true);
    }
  }
}

/// One step of an instruction or of a block's end, applied to the
/// registers in the order of the code.
abstract class Operation {
  Operation(this.line);
  final int line;
  Stmt? process(Registers r, Block block);
}

/// An operation given as a function.
class FnOperation extends Operation {
  FnOperation(super.line, this._run);
  final Stmt? Function(Registers r, Block block) _run;
  @override
  Stmt? process(Registers r, Block block) => _run(r, block);
}

class RegisterSet extends Operation {
  RegisterSet(super.line, this.register, this.value);
  final int register;
  final Expr value;

  @override
  Stmt? process(Registers r, Block block) {
    r.setValue(register, line, value);
    if (r.isAssignable(register, line)) {
      return Assignment.of(r.target(register, line), value);
    }
    return null;
  }
}

class TableSet extends Operation {
  TableSet(
    super.line,
    this.table,
    this.index,
    this.value, {
    required this.isTable,
    required this.timestamp,
  });
  final Expr table, index, value;
  final bool isTable;
  final int timestamp;

  @override
  Stmt? process(Registers r, Block block) {
    if (table.isTableLiteral && (value.isMultiple || table.isNewEntryAllowed)) {
      table.addEntry(TableEntry(index, value, !isTable, timestamp));
      return null;
    }
    return Assignment.of(TableTarget(table, index), value);
  }
}
