part of 'decompiler.dart';

/// Finds the blocks of the control flow from the jumps. Blocks are loops,
/// branches, breaks and the scopes of locals. The first pass finds the loops whose
/// jumps the second pass then reads as breaks.
extension on Decompiler {
  void _findReverseTargets() {
    _reverseTarget = List.filled(_length + 1, false);
    for (var line = 1; line <= _length; line++) {
      if (code.op(line) == Op.jmp && code.sbx(line) < 0) {
        _reverseTarget[line + 1 + code.sbx(line)] = true;
      }
    }
  }

  bool _loadsTrue(int line) =>
      code.op(line) == Op.loadBool && code.c(line) != 0;

  OuterBlock _handleBranches(bool first) {
    final oldBlocks = _blocks;
    final blocks = _blocks = <Block>[];
    final outer = OuterBlock(fn, _length);
    blocks.add(outer);
    final isBreak = List.filled(_length + 1, false);
    final loopRemoved = List.filled(_length + 1, false);
    if (!first) {
      for (final block in oldBlocks) {
        if (block is AlwaysLoop) blocks.add(block);
        if (block is BreakBlock) {
          blocks.add(block);
          isBreak[block.begin] = true;
        }
      }
      // Of two loops that start on one line, the shorter goes.
      final delete = <Block>[];
      for (final block in blocks) {
        if (block is! AlwaysLoop) continue;
        for (final other in blocks) {
          if (identical(block, other) || block.begin != other.begin) continue;
          if (block.end < other.end) {
            delete.add(block);
            loopRemoved[block.end - 1] = true;
          } else {
            delete.add(other);
            loopRemoved[other.end - 1] = true;
          }
        }
      }
      delete.forEach(blocks.remove);
    }
    _skip = List.filled(_length + 1, false);
    final stack = <Branch>[];
    var reduce = false, testset = false;
    var testsetEnd = -1;
    for (var line = 1; line <= _length; line++) {
      if (!_skip[line]) {
        final op = code.op(line);
        switch (op) {
          case Op.eq || Op.lt || Op.le:
            final node = CompareNode(
              switch (op) {
                Op.eq => '==',
                Op.lt => '<',
                _ => '<=',
              },
              code.b(line),
              code.c(line),
              code.a(line) != 0,
              line,
              line + 2,
              line + 2 + code.sbx(line + 1),
            );
            stack.add(node);
            _skip[line + 1] = true;
            if (code.op(node.end) == Op.loadBool) {
              if (code.c(node.end) != 0) {
                node.isCompareSet = true;
                node.setTarget = code.a(node.end);
              } else if (node.end - 1 >= 1 && _loadsTrue(node.end - 1)) {
                node.isCompareSet = true;
                node.setTarget = code.a(node.end);
              }
            }
            continue;
          case Op.test:
            stack.add(
              TestNode(
                code.a(line),
                code.c(line) != 0,
                line,
                line + 2,
                line + 2 + code.sbx(line + 1),
              ),
            );
            _skip[line + 1] = true;
            continue;
          case Op.testSet:
            testset = true;
            testsetEnd = line + 2 + code.sbx(line + 1);
            stack.add(
              TestSetNode(
                code.a(line),
                code.b(line),
                code.c(line) != 0,
                line,
                line + 2,
                line + 2 + code.sbx(line + 1),
              ),
            );
            _skip[line + 1] = true;
            continue;
          case Op.jmp:
            reduce = true;
            _jump(line, first, stack, isBreak, loopRemoved);
          case Op.forPrep:
            reduce = true;
            final a = code.a(line), end = line + 2 + code.sbx(line);
            blocks.add(ForBlock(fn, line + 1, end, a, _r));
            _skip[line + 1 + code.sbx(line)] = true;
            _r.setInternalLoopVariable(a, line, end);
            _r.setInternalLoopVariable(a + 1, line, end);
            _r.setInternalLoopVariable(a + 2, line, end);
            _r.setExplicitLoopVariable(a + 3, line, end);
          case Op.forLoop:
            throw StateError('FORLOOP without its FORPREP');
          default:
            reduce = _isStatement(line);
        }
      }
      if (line + 1 <= _length && _reverseTarget[line + 1]) reduce = true;
      if (testset && testsetEnd == line + 1) reduce = true;
      if (stack.isEmpty) reduce = false;
      if (reduce) {
        reduce = false;
        _reduce(line, stack, isBreak);
      }
    }
    _scopeBlocks();
    // Breaks that turned out to be jumps over an else part.
    blocks.removeWhere((b) => _skip[b.begin] && b is BreakBlock);
    stableSort(blocks, (a, b) => a.compareTo(b));
    _backup = null;
    return outer;
  }

  void _jump(
    int line,
    bool first,
    List<Branch> stack,
    List<bool> isBreak,
    List<bool> loopRemoved,
  ) {
    final tline = line + 1 + code.sbx(line);
    if (tline >= 2 && _loadsTrue(tline - 1)) {
      stack.add(TrueNode(code.a(tline - 1), false, line, line + 1, tline));
      _skip[line + 1] = true;
    } else if (code.op(tline) == Op.tforCall && !_skip[tline]) {
      final a = code.a(tline), c = code.c(tline);
      if (c == 0) throw StateError('TFORCALL without results');
      _r.setInternalLoopVariable(a, tline, line + 1);
      _r.setInternalLoopVariable(a + 1, tline, line + 1);
      _r.setInternalLoopVariable(a + 2, tline, line + 1);
      for (var i = 1; i <= c; i++) {
        _r.setExplicitLoopVariable(a + 2 + i, line, tline + 2);
      }
      _skip[tline] = true;
      _skip[tline + 1] = true;
      _blocks.add(TForBlock(fn, line + 1, tline + 2, a, c, _r));
    } else if (code.sbx(line) == 2 && _loadsTrue(line + 1)) {
      _blocks.add(BooleanIndicator(fn, line));
    } else if (code.op(tline) == Op.jmp && code.sbx(tline) + tline == line) {
      if (first) _blocks.add(AlwaysLoop(fn, line, tline + 1));
      _skip[tline] = true;
    } else if ((first || loopRemoved[line] || _reverseTarget[line + 1]) &&
        !isBreak[line]) {
      if (tline > line) {
        isBreak[line] = true;
        _blocks.add(BreakBlock(fn, line, tline));
      } else {
        final enclosing = _enclosingBreakableBlock(line);
        if (enclosing != null &&
            enclosing.breakable &&
            code.op(enclosing.end) == Op.jmp &&
            code.sbx(enclosing.end) + enclosing.end + 1 == tline) {
          isBreak[line] = true;
          _blocks.add(BreakBlock(fn, line, enclosing.end));
        } else {
          _blocks.add(AlwaysLoop(fn, tline, line + 1));
        }
      }
    }
  }

  /// Pops the conditions on [stack] into blocks.
  void _reduce(int line, List<Branch> stack, List<bool> isBreak) {
    final conditions = <Branch>[];
    final backups = <List<Branch>?>[];
    do {
      final top = stack.last;
      var isAssignNode = top is TestSetNode;
      var assignEnd = top.end;
      var compareCorrect = false;
      if (top is TrueNode) {
        isAssignNode = true;
        compareCorrect = true;
        assignEnd += code.c(assignEnd) != 0 ? 2 : 1;
      } else if (top.isCompareSet) {
        if (code.op(top.begin) != Op.loadBool || code.c(top.begin) == 0) {
          isAssignNode = true;
          assignEnd += code.c(assignEnd) != 0 ? 2 : 1;
          compareCorrect = true;
        }
      } else if (assignEnd - 3 >= 1 &&
          _loadsTrue(assignEnd - 2) &&
          code.op(assignEnd - 3) == Op.jmp &&
          code.sbx(assignEnd - 3) == 2) {
        if (top is TestNode && top.test == code.a(assignEnd - 2)) {
          isAssignNode = true;
        }
      } else if (assignEnd - 2 >= 1 &&
          _loadsTrue(assignEnd - 1) &&
          code.op(assignEnd - 2) == Op.jmp &&
          code.sbx(assignEnd - 2) == 2) {
        if (top is TestNode) {
          isAssignNode = true;
          assignEnd += 1;
        }
      } else if (assignEnd - 1 >= 1 &&
          _loadsTrue(assignEnd) &&
          code.op(assignEnd - 1) == Op.jmp &&
          code.sbx(assignEnd - 1) == 2) {
        if (top is TestNode) {
          isAssignNode = true;
          assignEnd += 2;
        }
      } else if (assignEnd - 1 >= 1 &&
          _r.isLocal(_assignment(assignEnd - 1), assignEnd - 1) &&
          assignEnd > top.line) {
        final decl = _r.declaration(_assignment(assignEnd - 1), assignEnd - 1)!;
        if (decl.begin == assignEnd - 1 && decl.end > assignEnd - 1) {
          isAssignNode = true;
        }
      }
      if (!compareCorrect &&
          assignEnd - 1 == top.begin &&
          _loadsTrue(top.begin)) {
        _backup = null;
        final begin = top.begin;
        assignEnd = begin + 2;
        final target = code.a(begin);
        conditions.add(
          popCompareSetCondition(stack, assignEnd, target)
            ..setTarget = target
            ..end = assignEnd
            ..begin = begin,
        );
      } else if (isAssignNode) {
        _backup = null;
        final target = top.setTarget, begin = top.begin;
        conditions.add(
          popSetCondition(stack, assignEnd, target)
            ..setTarget = target
            ..end = assignEnd
            ..begin = begin,
        );
      } else {
        final backup = _backup = <Branch>[];
        conditions.add(_popCondition(stack));
        final reversed = backup.reversed.toList();
        backup
          ..clear()
          ..addAll(reversed);
      }
      backups.add(_backup);
    } while (stack.isNotEmpty);
    do {
      _addConditionBlock(
        line,
        conditions.removeLast(),
        backups.removeLast(),
        isBreak,
      );
    } while (conditions.isNotEmpty);
  }

  void _addConditionBlock(
    int line,
    Branch cond,
    List<Branch>? backup,
    List<bool> isBreak,
  ) {
    var breakTarget = _breakTarget(cond.begin);
    final breakable = breakTarget >= 1;
    if (breakable &&
        code.op(breakTarget) == Op.jmp &&
        breakTarget != cond.end) {
      breakTarget += 1 + code.sbx(breakTarget);
    }
    if (breakable && breakTarget == cond.end) {
      final immediate = _enclosingBlock(cond.begin);
      var loopStart = immediate.end;
      if (identical(immediate, _enclosingBreakableBlock(cond.begin))) {
        loopStart--;
      }
      final stop = cond.begin > immediate.begin ? cond.begin : immediate.begin;
      for (var l = loopStart; l >= stop; l--) {
        if (code.op(l) == Op.jmp && l + 1 + code.sbx(l) == breakTarget) {
          cond.end = l;
          break;
        }
      }
    }
    // A branch has a tail when a jump is just before its end.
    var hasTail = cond.end >= 2 && code.op(cond.end - 1) == Op.jmp;
    var tail = hasTail ? cond.end + code.sbx(cond.end - 1) : -1;
    final originalTail = tail;
    final enclosing = _enclosingUnprotectedBlock(cond.begin);
    if (enclosing != null) {
      // Undoes the compiler's redirection of a jump to a jump.
      if (enclosing.loopback == cond.end) {
        cond.end = enclosing.end - 1;
        hasTail = cond.end >= 2 && code.op(cond.end - 1) == Op.jmp;
        tail = hasTail ? cond.end + code.sbx(cond.end - 1) : -1;
      }
      if (hasTail && enclosing.loopback == tail) tail = enclosing.end - 1;
    }
    final blocks = _blocks;
    if (cond.isSet) {
      var empty = cond.begin == cond.end;
      if (code.op(cond.begin) == Op.jmp &&
          code.sbx(cond.begin) == 2 &&
          _loadsTrue(cond.begin + 1)) {
        empty = true;
      }
      blocks.add(
        SetBlock(fn, cond, cond.setTarget, cond.begin, cond.end, empty, _r),
      );
    } else if (_loadsTrue(cond.begin)) {
      final begin = cond.begin;
      final target = code.a(begin);
      if (code.b(begin) == 0) cond = cond.invert();
      blocks.add(CompareBlock(fn, begin, begin + 2, target, cond));
    } else if (cond.end < cond.begin) {
      if (isBreak[cond.end - 1]) {
        _skip[cond.end - 1] = true;
        blocks.add(WhileBlock(fn, cond.invert(), originalTail, _r));
      } else {
        blocks.add(RepeatBlock(fn, cond, _r));
      }
    } else if (hasTail) {
      final endOp = code.op(cond.end - 2);
      final isEndCondJump =
          endOp == Op.eq ||
          endOp == Op.le ||
          endOp == Op.lt ||
          endOp == Op.test ||
          endOp == Op.testSet;
      if (tail > cond.end || (tail == cond.end && !isEndCondJump)) {
        final op = code.op(tail - 1);
        final loopback2 = tail + code.sbx(tail - 1);
        final loopEnd = op == Op.jmp || op == Op.forLoop || op == Op.tforLoop;
        if (loopEnd && loopback2 <= cond.begin && !isBreak[tail - 1]) {
          blocks.add(IfThenEndBlock(fn, cond, backup, _r));
        } else {
          _skip[cond.end - 1] = true;
          final emptyElse = tail == cond.end;
          blocks.add(IfThenElseBlock(fn, cond, originalTail, emptyElse, _r));
          if (!emptyElse) blocks.add(ElseEndBlock(fn, cond.end, tail));
        }
      } else {
        final loopback = tail;
        var existsStatement = false;
        for (var l = loopback; l < cond.begin; l++) {
          if (!_skip[l] && _isStatement(l)) {
            existsStatement = true;
            break;
          }
        }
        if (loopback >= cond.begin || existsStatement) {
          blocks.add(IfThenEndBlock(fn, cond, backup, _r));
        } else {
          _skip[cond.end - 1] = true;
          blocks.add(WhileBlock(fn, cond, originalTail, _r));
        }
      }
    } else {
      blocks.add(IfThenEndBlock(fn, cond, backup, _r));
    }
  }

  /// Adds a `do ... end` for each local whose scope no block ends.
  void _scopeBlocks() {
    for (final decl in declList) {
      if (decl.forLoop || decl.forLoopExplicit) continue;
      var needsDoEnd = true;
      for (final block in _blocks) {
        if (block.contains(decl.begin) && block.scopeEnd == decl.end) {
          needsDoEnd = false;
          break;
        }
      }
      if (needsDoEnd) _blocks.add(DoEndBlock(fn, decl.begin, decl.end + 1));
    }
  }

  int _breakTarget(int line) {
    int? t;
    for (final block in _blocks) {
      if (block.breakable && block.contains(line)) {
        if (t == null || block.end < t) t = block.end;
      }
    }
    return t ?? -1;
  }

  Block _enclosingBlock(int line) {
    var enclosing = _blocks[0];
    for (var i = 1; i < _blocks.length; i++) {
      final next = _blocks[i];
      if (next.isContainer &&
          enclosing.containsBlock(next) &&
          next.contains(line)) {
        enclosing = next;
      }
    }
    return enclosing;
  }

  Block? _enclosingBreakableBlock(int line) {
    final outer = _blocks[0];
    var enclosing = outer;
    for (var i = 1; i < _blocks.length; i++) {
      final next = _blocks[i];
      if (enclosing.containsBlock(next) &&
          next.contains(line) &&
          next.breakable) {
        enclosing = next;
      }
    }
    return identical(enclosing, outer) ? null : enclosing;
  }

  Block? _enclosingUnprotectedBlock(int line) {
    final outer = _blocks[0];
    var enclosing = outer;
    for (var i = 1; i < _blocks.length; i++) {
      final next = _blocks[i];
      if (enclosing.containsBlock(next) &&
          next.contains(line) &&
          next.isUnprotected) {
        enclosing = next;
      }
    }
    return identical(enclosing, outer) ? null : enclosing;
  }

  /// Returns true for a line that writes a local or has an effect.
  bool _isStatement(int line) {
    final a = code.a(line);
    switch (code.op(line)) {
      case Op.move || Op.loadK || Op.loadBool || Op.getUpval || Op.getTabUp:
      case Op.getTable || Op.newTable || Op.add || Op.sub || Op.mul:
      case Op.div || Op.mod || Op.pow || Op.unm || Op.not || Op.len:
      case Op.concat || Op.closure:
        return _r.isLocal(a, line);
      case Op.loadNil:
        // B is taken as the last register, as unluac does for Lua 5.1.
        for (var reg = a; reg <= code.b(line); reg++) {
          if (_r.isLocal(reg, line)) return true;
        }
        return false;
      case Op.setTabUp || Op.setUpval || Op.setTable || Op.jmp:
      case Op.tailCall || Op.ret || Op.forLoop || Op.forPrep:
      case Op.tforCall || Op.tforLoop:
        return true;
      case Op.self:
        return _r.isLocal(a, line) || _r.isLocal(a + 1, line);
      case Op.eq || Op.lt || Op.le || Op.test || Op.testSet || Op.setList:
        return false;
      case Op.call:
        var c = code.c(line);
        if (c == 1) return true;
        if (c == 0) c = _registers - a + 1;
        for (var reg = a; reg < a + c - 1; reg++) {
          if (_r.isLocal(reg, line)) return true;
        }
        return false;
      case Op.vararg:
        var b = code.b(line);
        if (b == 0) b = _registers - a + 1;
        for (var reg = a; reg < a + b - 1; reg++) {
          if (_r.isLocal(reg, line)) return true;
        }
        return false;
      case Op.loadKx || Op.extraArg:
        throw StateError('illegal opcode ${code.op(line)}');
    }
  }

  /// The one register that [line] assigns, or -1.
  int _assignment(int line) {
    final a = code.a(line);
    switch (code.op(line)) {
      case Op.move || Op.loadK || Op.loadBool || Op.getUpval || Op.getTabUp:
      case Op.getTable || Op.newTable || Op.add || Op.sub || Op.mul:
      case Op.div || Op.mod || Op.pow || Op.unm || Op.not || Op.len:
      case Op.concat || Op.closure:
        return a;
      case Op.loadNil:
        return a == code.b(line) ? a : -1;
      case Op.call:
        return code.c(line) == 2 ? a : -1;
      case Op.vararg:
        return code.c(line) == 2 ? code.b(line) : -1;
      case Op.loadKx || Op.extraArg:
        throw StateError('illegal opcode ${code.op(line)}');
      default:
        return -1;
    }
  }
}
