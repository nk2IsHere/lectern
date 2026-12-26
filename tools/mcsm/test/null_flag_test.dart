import 'package:test/test.dart';

import '../../lint/null_flag.dart';

void main() {
  List<(int, String, String)> hits(String body) => [
    for (final h in nullFlagsIn('void f(T? a, U? b, int n) {\n$body\n}'))
      (h.line, h.name, h.flag),
  ];

  test('a loop that reads a variable behind a flag', () {
    expect(
      hits('''
final has = a != null && b != null;
for (var i = 0; i < n; i++) {
  if (has) g(a.values[i]);
}'''),
      [(3, 'a', 'has')],
    );
    expect(
      hits('''
final none = a == null;
while (n-- > 0) {
  if (none) continue;
  g(a[n]);
}'''),
      [(3, 'a', 'none')],
    );
    expect(
      hits('''
final has = a != null;
for (final x in xs) {
  if (has) a.add(x);
}'''),
      [(3, 'a', 'has')],
    );
  });

  test('guards that hold', () {
    // The test stands in the loop.
    expect(
      hits('''
final has = a != null && b != null;
for (var i = 0; i < n; i++) {
  if (has && a != null) g(a.values[i]);
}'''),
      isEmpty,
    );
    // The flag guards the loop as a whole.
    expect(
      hits('''
final has = a != null;
if (has) {
  for (var i = 0; i < n; i++) {
    g(a.values[i]);
  }
}'''),
      isEmpty,
    );
    expect(
      hits('''
final size = a == null ? 0 : a.length;
for (var i = 0; i < size; i++) {
  g(a?.values[i]);
}'''),
      isEmpty,
    );
  });
}
