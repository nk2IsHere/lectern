/// The text of a view with unluac's indentation of two spaces a level,
/// written before the first text of a line.
class LuaOut {
  final StringBuffer _b = StringBuffer();
  int indentation = 0;
  int _position = 0;

  void indent() => indentation += 2;
  void dedent() => indentation -= 2;

  void _start() {
    if (_position == 0) {
      for (var i = indentation; i != 0; i--) {
        _b.write(' ');
        _position++;
      }
    }
  }

  void print(String s) {
    _start();
    _b.write(s);
    _position += s.length;
  }

  void println([String? s]) {
    if (s != null) print(s);
    _start();
    _b.write('\n');
    _position = 0;
  }

  @override
  String toString() => _b.toString();
}
