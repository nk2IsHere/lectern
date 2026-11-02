// The director's-comments stripper of "First Line" and SubtitleGetText (see
// formats/telltale/engine-api/dialog.md, "Dialog bindings").

/// `StripPairs([, ])`, then `StripPairs({, })`, then a trim of " \t\r\n".
String stripDirections(String s) =>
    _trim(_stripPairs(_stripPairs(s, '[', ']'), '{', '}'));

/// `StripPairs` with collapse: each `open…close` pair goes, with the spaces
/// around it beyond one (none kept after a full stop).
String _stripPairs(String s, String open, String close) {
  while (true) {
    var a = s.indexOf(open);
    if (a < 0) return s;
    var b = s.indexOf(close, a + 1);
    if (b < 0 || a >= b) return s;
    var before = 0;
    var i = a - 1;
    while (i >= 0 && s.codeUnitAt(i) == 0x20) {
      before++;
      i--;
    }
    final dot = i >= 0 && s.codeUnitAt(i) == 0x2E;
    var after = 0;
    for (var j = b + 1; j < s.length && s.codeUnitAt(j) == 0x20; j++) {
      after++;
    }
    final extra = before + after - (dot ? 2 : 1);
    if (extra > 0) {
      final rb = before < extra ? before : extra;
      final ra = after < extra - rb ? after : extra - rb;
      a -= rb;
      b += ra;
    }
    s = s.substring(0, a) + s.substring(b + 1);
  }
}

String _trim(String s) {
  bool ws(int c) => c == 0x20 || c == 0x09 || c == 0x0D || c == 0x0A;
  var a = 0, b = s.length;
  while (a < b && ws(s.codeUnitAt(a))) {
    a++;
  }
  while (b > a && ws(s.codeUnitAt(b - 1))) {
    b--;
  }
  return s.substring(a, b);
}
