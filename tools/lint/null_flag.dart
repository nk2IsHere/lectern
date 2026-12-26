// Refuses a loop that reads a nullable variable whose only guard is a flag with
// the test for null, such as
//
//   final textured = texture != null && uv != null;
//   for (…) {
//     if (textured) sum += texture.texels[i];
//   }
//
// The analyzer accepts it, as the flag promotes the variable. The release
// compiler of Dart 3.13 then reads `texture.texels` ahead of the loop, where
// nothing guards it, and the program ends without an error when the variable is
// null. Tests run on the JIT, which does not. A test for null in the loop itself
// holds the read back. Run it from the repository root. Usage --help.
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';

const usage = '''
dart tools/lint/lint.dart null_flag [<path>…]

Lists the loops in packages/, apps/ and mods/, or in the given files and
folders, that read a nullable variable which only a flag declared ahead of the
loop guards, and exits with 1 when there are any. Tests are left out.''';

const _roots = ['packages/', 'apps/', 'mods/'];
const _left = ['/test/', '/integration_test/', '/.dart_tool/', '/build/'];

void main(List<String> args) {
  if (args.contains('--help') || args.contains('-h')) {
    stdout.writeln(usage);
    return;
  }
  var hits = 0, files = 0;
  for (final root in args.isEmpty ? _roots : args) {
    final found = FileSystemEntity.isFileSync(root)
        ? [File(root)]
        : Directory(root).listSync(recursive: true).whereType<File>();
    for (final f in found) {
      if (!f.path.endsWith('.dart') || _left.any(f.path.contains)) continue;
      files++;
      for (final h in nullFlagsIn(f.readAsStringSync())) {
        stdout.writeln(
          '${f.path}:${h.line}: the loop reads ${h.name}, which only '
          '${h.flag} guards. Test ${h.name} for null in the loop.',
        );
        hits++;
      }
    }
  }
  stdout.writeln('null_flag: $files files, $hits loops');
  if (hits > 0) exitCode = 1;
}

/// A loop at [line] that reads [name] behind [flag].
typedef NullFlag = ({int line, String name, String flag});

/// The loops of the source [code] that read a variable behind a flag.
List<NullFlag> nullFlagsIn(String code) {
  final r = parseString(content: code, throwIfDiagnostics: false);
  final out = <NullFlag>[];
  r.unit.accept(
    _Flags((name, flag, loop) {
      out.add((
        line: r.lineInfo.getLocation(loop.offset).lineNumber,
        name: name,
        flag: flag,
      ));
    }),
  );
  return out;
}

/// Finds the flags of each block and the loops after them.
class _Flags extends RecursiveAstVisitor<void> {
  _Flags(this.found);
  final void Function(String name, String flag, AstNode loop) found;

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    super.visitVariableDeclaration(node);
    final value = node.initializer;
    final block = node.thisOrAncestorOfType<Block>();
    if (value == null || block == null) return;
    final names = <String>{};
    _testsOf(value, names);
    if (names.isEmpty) return;
    block.accept(
      _Loops(node.end, (loop) {
        final read = _Reads()..take(loop);
        if (!read.names.contains(node.name.lexeme)) return;
        for (final n in names) {
          if (read.fields.contains(n) && !read.tested.contains(n)) {
            found(n, node.name.lexeme, loop);
          }
        }
      }),
    );
  }

  /// Adds the variables that the condition [e] tests for null. A choice between
  /// two values is no condition.
  static void _testsOf(Expression e, Set<String> out) {
    switch (e) {
      case ParenthesizedExpression():
        _testsOf(e.expression, out);
      case PrefixExpression() when e.operator.type == TokenType.BANG:
        _testsOf(e.operand, out);
      case BinaryExpression(:final operator)
          when operator.type == TokenType.AMPERSAND_AMPERSAND ||
              operator.type == TokenType.BAR_BAR:
        _testsOf(e.leftOperand, out);
        _testsOf(e.rightOperand, out);
      case BinaryExpression():
        if (testedIn(e) case final name?) out.add(name);
    }
  }

  /// The variable that [e] compares with null.
  static String? testedIn(BinaryExpression e) {
    final t = e.operator.type;
    if (t != TokenType.BANG_EQ && t != TokenType.EQ_EQ) return null;
    if (e.rightOperand is! NullLiteral) return null;
    return switch (e.leftOperand) {
      final SimpleIdentifier i => i.name,
      _ => null,
    };
  }
}

/// Gives the outermost loops of a block that begin after an offset.
class _Loops extends RecursiveAstVisitor<void> {
  _Loops(this.after, this.found);
  final int after;
  final void Function(AstNode loop) found;

  void _loop(AstNode n, void Function() inside) =>
      n.offset > after ? found(n) : inside();

  @override
  void visitForStatement(ForStatement node) =>
      _loop(node, () => super.visitForStatement(node));
  @override
  void visitWhileStatement(WhileStatement node) =>
      _loop(node, () => super.visitWhileStatement(node));
  @override
  void visitDoStatement(DoStatement node) =>
      _loop(node, () => super.visitDoStatement(node));
}

/// The variables that a piece of code names, reads a member or an element of
/// and tests for null.
class _Reads extends RecursiveAstVisitor<void> {
  final names = <String>{}, fields = <String>{}, tested = <String>{};

  void take(AstNode n) => n.accept(this);

  void _read(Expression? target) {
    if (target case final SimpleIdentifier i) fields.add(i.name);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) => names.add(node.name);

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    fields.add(node.prefix.name);
    super.visitPrefixedIdentifier(node);
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    if (!node.isNullAware) _read(node.target);
    super.visitPropertyAccess(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (!node.isNullAware) _read(node.target);
    super.visitMethodInvocation(node);
  }

  @override
  void visitIndexExpression(IndexExpression node) {
    if (!node.isNullAware) _read(node.target);
    super.visitIndexExpression(node);
  }

  @override
  void visitCascadeExpression(CascadeExpression node) {
    if (!node.isNullAware) _read(node.target);
    super.visitCascadeExpression(node);
  }

  @override
  void visitBinaryExpression(BinaryExpression node) {
    if (_Flags.testedIn(node) case final name?) tested.add(name);
    super.visitBinaryExpression(node);
  }
}
