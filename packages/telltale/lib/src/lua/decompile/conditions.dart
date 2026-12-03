part of 'decompiler.dart';

/// Combines the conditions on the stack into `and` and `or` branches.
extension on Decompiler {
  Branch _popCondition(List<Branch> stack) {
    var branch = stack.removeLast();
    _backup?.add(branch);
    if (branch is TestSetNode) throw StateError('test-set in a condition');
    var begin = branch.begin;
    if (code.op(branch.begin) == Op.jmp) begin += 1 + code.sbx(branch.begin);
    while (stack.isNotEmpty) {
      final next = stack.last;
      if (next is TestSetNode) break;
      if (next.end == begin) {
        branch = OrBranch(_popCondition(stack).invert(), branch);
      } else if (next.end == branch.end) {
        branch = AndBranch(_popCondition(stack), branch);
      } else {
        break;
      }
    }
    return branch;
  }

  int _adjustLine(int line, int target) {
    var l = line;
    while (l >= 1 &&
        code.op(l) == Op.loadBool &&
        (target == -1 || code.a(l) == target)) {
      l--;
    }
    if (l == line) return l;
    l++;
    return code.c(l) != 0 ? l + 2 : l + 1;
  }

  Branch _popSetHelper(
    List<Branch> stack,
    bool invert,
    int assignEnd,
    int target,
  ) {
    var branch = stack.removeLast();
    var begin = branch.begin, end = branch.end;
    if (invert) branch = branch.invert();
    begin = _adjustLine(begin, target);
    end = _adjustLine(end, target);
    final bTarget = branch.setTarget;
    while (stack.isNotEmpty) {
      final next = stack.last;
      bool nInvert;
      var nEnd = next.end;
      if (code.op(nEnd) == Op.loadBool &&
          (target == -1 || code.a(nEnd) == target)) {
        nInvert = code.b(nEnd) != 0;
        nEnd = _adjustLine(nEnd, target);
      } else if (next is TestSetNode) {
        nInvert = next.inverted;
      } else if (next is TestNode) {
        nInvert = next.inverted;
      } else {
        nInvert = false;
        if (nEnd >= assignEnd) break;
      }
      final addr = nInvert == invert ? end : begin;
      if (addr == nEnd) {
        final inner = _popSetHelper(stack, nInvert, assignEnd, target);
        branch = nInvert ? OrBranch(inner, branch) : AndBranch(inner, branch);
        branch.end = nEnd;
      } else {
        if (branch is! TestSetNode) {
          stack.add(branch);
          branch = _popCondition(stack);
        }
        break;
      }
    }
    return branch
      ..isSet = true
      ..setTarget = bTarget;
  }
}

extension DecompilerSets on Decompiler {
  Branch popSetCondition(List<Branch> stack, int assignEnd, int target) {
    stack.add(AssignNode(assignEnd - 1, assignEnd, assignEnd));
    return _popSetHelper(stack, false, assignEnd, target);
  }

  Branch popCompareSetCondition(List<Branch> stack, int assignEnd, int target) {
    final top = stack.removeLast();
    final invert = code.b(top.begin) == 0;
    top
      ..begin = assignEnd
      ..end = assignEnd;
    stack.add(top);
    return _popSetHelper(stack, invert, assignEnd, target);
  }
}
