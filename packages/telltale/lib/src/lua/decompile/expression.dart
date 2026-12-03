import 'code.dart';
import 'constant.dart';
import 'decompiler.dart';
import 'output.dart';
import 'registers.dart';
import 'statement.dart';

const precOr = 1, precAnd = 2, precCompare = 3, precConcat = 8;
const precAdd = 9, precMul = 10, precUnary = 11, precPow = 12, precAtomic = 13;
const assocNone = 0, assocLeft = 1, assocRight = 2;

/// An expression of the decompiled text. The defaults that throw are the
/// questions only some kinds answer.
abstract class Expr {
  Expr(this.precedence);
  final int precedence;

  void print(Decompiler d, LuaOut out);

  /// Prints the expression inside braces, where a leading brace needs
  /// parentheses.
  void printBraced(Decompiler d, LuaOut out) => print(d, out);

  /// Prints the expression where several values are taken.
  void printMultiple(Decompiler d, LuaOut out) => print(d, out);

  /// The index of the last constant in the expression, or -1.
  int get constantIndex;

  bool get beginsWithParen => false;
  bool get isNil => false;
  bool get isClosure => false;
  bool get isConstant => false;

  /// Needs parentheses before it can be indexed or called.
  bool get isUngrouped => false;
  bool isUpvalueOf(int register) => throw StateError('not a closure');
  bool get isBoolean => false;
  bool get isInteger => false;
  int get asInteger => throw StateError('not an integer');
  bool get isString => false;
  bool get isIdentifier => false;

  /// Has the form `{Name .} Name`.
  bool get isDotChain => false;
  int get closureUpvalueLine => throw StateError('not a closure');
  void printClosure(Decompiler d, LuaOut out, Target name) =>
      throw StateError('not a closure');
  String get asName => throw StateError('not a name');
  bool get isTableLiteral => false;
  bool get isNewEntryAllowed => throw StateError('not a table');
  void addEntry(TableEntry entry) => throw StateError('not a table');

  /// Has more than one result stored into registers.
  bool get isMultiple => false;
  bool get isMemberAccess => false;
  Expr get table => throw StateError('not an index');
  String get field => throw StateError('not an index');
  bool get isBrief => false;
  bool isEnvironmentTable(Decompiler d) => false;
}

/// Prints [exprs] with commas. The first value that has several results
/// ends the list.
void printExprs(
  Decompiler d,
  LuaOut out,
  List<Expr> exprs, {
  required bool linebreak,
  required bool multiple,
}) {
  for (var i = 0; i < exprs.length; i++) {
    final e = exprs[i];
    if (i + 1 == exprs.length || e.isMultiple) {
      multiple ? e.printMultiple(d, out) : e.print(d, out);
      break;
    }
    e.print(d, out);
    out.print(',');
    linebreak ? out.println() : out.print(' ');
  }
}

int _max(int a, int b) => a > b ? a : b;

final Expr nilExpr = ConstExpr(Constant.nil(), -1);

class BinaryExpr extends Expr {
  BinaryExpr(this.op, this.left, this.right, super.precedence, this.assoc);
  BinaryExpr.concat(Expr l, Expr r) : this('..', l, r, precConcat, assocRight);
  final String op;
  final Expr left, right;
  final int assoc;

  @override
  bool get isUngrouped => !beginsWithParen;
  @override
  int get constantIndex => _max(left.constantIndex, right.constantIndex);
  @override
  bool get beginsWithParen => _leftGroup || left.beginsWithParen;

  bool get _leftGroup =>
      precedence > left.precedence ||
      (precedence == left.precedence && assoc == assocRight);
  bool get _rightGroup =>
      precedence > right.precedence ||
      (precedence == right.precedence && assoc == assocLeft);

  @override
  void print(Decompiler d, LuaOut out) {
    final lg = _leftGroup, rg = _rightGroup;
    if (lg) out.print('(');
    left.print(d, out);
    if (lg) out.print(')');
    out.print(' $op ');
    if (rg) out.print('(');
    right.print(d, out);
    if (rg) out.print(')');
  }
}

/// The binary expression of an arithmetic opcode.
Expr arithmetic(Op op, Expr l, Expr r) => switch (op) {
  Op.add => BinaryExpr('+', l, r, precAdd, assocLeft),
  Op.sub => BinaryExpr('-', l, r, precAdd, assocLeft),
  Op.mul => BinaryExpr('*', l, r, precMul, assocLeft),
  Op.div => BinaryExpr('/', l, r, precMul, assocLeft),
  Op.mod => BinaryExpr('%', l, r, precMul, assocLeft),
  Op.pow => BinaryExpr('^', l, r, precPow, assocRight),
  _ => throw StateError('not arithmetic: $op'),
};

class UnaryExpr extends Expr {
  UnaryExpr(this.op, this.expr) : super(precUnary);
  final String op;
  final Expr expr;

  @override
  bool get isUngrouped => true;
  @override
  int get constantIndex => expr.constantIndex;

  @override
  void print(Decompiler d, LuaOut out) {
    out.print(op);
    final g = precedence > expr.precedence;
    if (g) out.print('(');
    expr.print(d, out);
    if (g) out.print(')');
  }
}

class ConstExpr extends Expr {
  ConstExpr(this.constant, this.index) : super(precAtomic);
  final Constant constant;
  final int index;

  @override
  int get constantIndex => index;
  @override
  void print(Decompiler d, LuaOut out) => constant.print(out);
  @override
  void printBraced(Decompiler d, LuaOut out) =>
      constant.print(out, braced: true);
  @override
  bool get isConstant => true;
  @override
  bool get isUngrouped => true;
  @override
  bool get isNil => constant.isNil;
  @override
  bool get isBoolean => constant.isBoolean;
  @override
  bool get isInteger => constant.isInteger;
  @override
  int get asInteger => constant.asInteger;
  @override
  bool get isString => constant.isString;
  @override
  bool get isIdentifier => constant.isIdentifier;
  @override
  String get asName => constant.asName;
  @override
  bool get isBrief => !constant.isString || constant.asName.length <= 10;
}

class LocalExpr extends Expr {
  LocalExpr(this.decl) : super(precAtomic);
  final Declaration decl;

  @override
  int get constantIndex => -1;
  @override
  bool get isDotChain => true;
  @override
  void print(Decompiler d, LuaOut out) => out.print(decl.name);
  @override
  bool get isBrief => true;
}

class UpvalueExpr extends Expr {
  UpvalueExpr(this.name) : super(precAtomic);
  final String name;

  @override
  int get constantIndex => -1;
  @override
  bool get isDotChain => true;
  @override
  void print(Decompiler d, LuaOut out) => out.print(name);
  @override
  bool get isBrief => true;
  @override
  bool isEnvironmentTable(Decompiler d) => name == '_ENV';
}

class VarargExpr extends Expr {
  VarargExpr({required this.multiple}) : super(precAtomic);
  final bool multiple;

  @override
  int get constantIndex => -1;
  @override
  void print(Decompiler d, LuaOut out) => out.print(multiple ? '...' : '(...)');
  @override
  bool get isMultiple => multiple;
}

class IndexExpr extends Expr {
  IndexExpr(this.tableExpr, this.index) : super(precAtomic);
  final Expr tableExpr, index;

  @override
  int get constantIndex => _max(tableExpr.constantIndex, index.constantIndex);

  @override
  void print(Decompiler d, LuaOut out) {
    final global = tableExpr.isEnvironmentTable(d) && index.isIdentifier;
    if (!global) {
      if (tableExpr.isUngrouped) {
        out.print('(');
        tableExpr.print(d, out);
        out.print(')');
      } else {
        tableExpr.print(d, out);
      }
    }
    if (index.isIdentifier) {
      if (!global) out.print('.');
      out.print(index.asName);
    } else {
      out.print('[');
      index.printBraced(d, out);
      out.print(']');
    }
  }

  @override
  bool get isDotChain => index.isIdentifier && tableExpr.isDotChain;
  @override
  bool get isMemberAccess => index.isIdentifier;
  @override
  bool get beginsWithParen =>
      tableExpr.isUngrouped || tableExpr.beginsWithParen;
  @override
  Expr get table => tableExpr;
  @override
  String get field => index.asName;
}

class CallExpr extends Expr {
  CallExpr(this.function, this.arguments, {required this.multiple})
    : super(precAtomic);
  final Expr function;
  final List<Expr> arguments;
  final bool multiple;

  @override
  int get constantIndex {
    var i = function.constantIndex;
    for (final a in arguments) {
      i = _max(a.constantIndex, i);
    }
    return i;
  }

  @override
  bool get isMultiple => multiple;

  @override
  void printMultiple(Decompiler d, LuaOut out) {
    if (!multiple) out.print('(');
    print(d, out);
    if (!multiple) out.print(')');
  }

  bool get _isMethodCall =>
      function.isMemberAccess &&
      arguments.isNotEmpty &&
      identical(function.table, arguments[0]);

  @override
  bool get beginsWithParen {
    final head = _isMethodCall ? function.table : function;
    return head.isUngrouped || head.beginsWithParen;
  }

  @override
  void print(Decompiler d, LuaOut out) {
    final method = _isMethodCall;
    final head = method ? function.table : function;
    if (head.isUngrouped) {
      out.print('(');
      head.print(d, out);
      out.print(')');
    } else {
      head.print(d, out);
    }
    if (method) out.print(':${function.field}');
    out.print('(');
    printExprs(
      d,
      out,
      method ? arguments.sublist(1) : arguments,
      linebreak: false,
      multiple: true,
    );
    out.print(')');
  }
}

class TableEntry {
  TableEntry(this.key, this.value, this.isList, this.timestamp);
  final Expr key, value;
  final bool isList;
  final int timestamp;
}

class TableLiteralExpr extends Expr {
  TableLiteralExpr(int arraySize, int hashSize)
    : _capacity = arraySize + hashSize,
      super(precAtomic);
  final List<TableEntry> _entries = [];
  final int _capacity;
  bool _isObject = true, _isList = true;
  int _listLength = 1;

  @override
  int get constantIndex {
    var i = -1;
    for (final e in _entries) {
      i = _max(e.key.constantIndex, i);
      i = _max(e.value.constantIndex, i);
    }
    return i;
  }

  @override
  void print(Decompiler d, LuaOut out) {
    stableSort(_entries, (a, b) => a.timestamp.compareTo(b.timestamp));
    _listLength = 1;
    if (_entries.isEmpty) {
      out.print('{}');
      return;
    }
    var lineBreak =
        _isList && _entries.length > 5 ||
        _isObject && _entries.length > 2 ||
        !_isObject;
    if (!lineBreak && _entries.any((e) => !e.value.isBrief)) lineBreak = true;
    out.print('{');
    if (lineBreak) {
      out.println();
      out.indent();
    }
    _printEntry(d, 0, out);
    if (!_entries[0].value.isMultiple) {
      for (var i = 1; i < _entries.length; i++) {
        out.print(',');
        lineBreak ? out.println() : out.print(' ');
        _printEntry(d, i, out);
        if (_entries[i].value.isMultiple) break;
      }
    }
    if (lineBreak) {
      out.println();
      out.dedent();
    }
    out.print('}');
  }

  void _printEntry(Decompiler d, int i, LuaOut out) {
    final e = _entries[i];
    final multiple = i + 1 >= _entries.length || e.value.isMultiple;
    if (e.isList && e.key.isInteger && _listLength == e.key.asInteger) {
      multiple ? e.value.printMultiple(d, out) : e.value.print(d, out);
      _listLength++;
    } else if (_isObject && e.key.isIdentifier) {
      out.print('${e.key.asName} = ');
      e.value.print(d, out);
    } else {
      out.print('[');
      e.key.printBraced(d, out);
      out.print('] = ');
      e.value.print(d, out);
    }
  }

  @override
  bool get isTableLiteral => true;
  @override
  bool get isUngrouped => true;
  @override
  bool get isNewEntryAllowed => _entries.length < _capacity;
  @override
  void addEntry(TableEntry entry) {
    _entries.add(entry);
    _isObject = _isObject && (entry.isList || entry.key.isIdentifier);
    _isList = _isList && entry.isList;
  }

  @override
  bool get isBrief => false;
}

/// Sorts [list] in place keeping the order of equal items, as Java's
/// `Collections.sort` does.
void stableSort<T>(List<T> list, int Function(T, T) compare) {
  for (var i = 1; i < list.length; i++) {
    final x = list[i];
    var j = i - 1;
    while (j >= 0 && compare(list[j], x) > 0) {
      list[j + 1] = list[j];
      j--;
    }
    list[j + 1] = x;
  }
}
