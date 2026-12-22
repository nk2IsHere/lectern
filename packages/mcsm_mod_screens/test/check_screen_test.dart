import 'package:mcsm_mod_screens/mcsm_mod_screens.dart';
import 'package:test/test.dart';

String _screen(String root) => 'import core;\nimport lectern;\n\n$root';

String _nested(int n) =>
    _screen('widget root = ${'Center(child: ' * n}Center()${')' * n};');

void main() {
  test('a screen with loops, switches, events and own widgets has no '
      'mistake', () {
    expect(
      checkModScreen(
        _screen('''
widget Node = Positioned(
  start: args.node.x,
  child: Button(
    label: args.node.title,
    color: switch args.node.taken { true: 0xFF80FF80, default: 0xFFFFFFFF },
    onPress: event "pick" { item: args.node.id, value: true },
  ),
);
widget root { open: false } = PanZoom(
  width: 4000.0,
  height: 2000.0,
  children: [
    ...for n in data.nodes: Node(node: n),
    Button(label: "Open", onPress: set state.open = true),
  ],
);
'''),
      ),
      isNull,
    );
  });

  test('a list has stops and fades', () {
    expect(
      checkModScreen(
        _screen('''
widget root = ListView(
  reverse: true,
  fade: 40,
  show: data.list.show,
  stops: [...for s in data.stops: s.at],
  children: [...for l in data.lines: Text(text: l.text)],
);
'''),
      ),
      isNull,
    );
  });

  final mistakes = <String, (String, String)>{
    'a syntax error gives its line': (
      _screen('widget root = Text(text: "a";\n'),
      'Line 4, column',
    ),
    'no widget root': (_screen('widget main = Text();'), 'no widget "root"'),
    'an unknown widget': (
      _screen('widget root = Center(\n  child: Txet(text: "a"),\n);'),
      'Line 5: There is no widget Txet.',
    ),
    'a widget of core that is not offered': (
      _screen('widget root = Image(source: "x");'),
      'There is no widget Image.',
    ),
    'a widget without its import': (
      'import core;\nwidget root = Text(text: "a");',
      'Line 2: The widget Text needs "import lectern;"',
    ),
    'another library': (
      'import core.widgets;\nwidget root = Center();',
      'Line 1: There is no library "core.widgets"',
    ),
    'an unknown argument': (
      _screen('widget root = Button(lable: "a");'),
      'The widget Button has no argument "lable"',
    ),
    'an event with another argument': (
      _screen('widget root = Button(onPress: event "go" { target: "a" });'),
      'has the argument "target"',
    ),
    'a widget that contains itself': (
      _screen(
        'widget A = Center(child: B());\nwidget B = A();\n'
        'widget root = A();',
      ),
      'The widget A contains itself',
    ),
    'a widget declared twice': (
      _screen('widget root = Text();\nwidget root = Text();'),
      'declared twice',
    ),
    'a parser that runs out of stack': (_nested(60000), 'too deeply'),
    'deep nesting': (_nested(2000), 'too deeply'),
    'a file over 1 MB': (' ' * (longestScreen + 1), 'larger than 1 MB'),
  };
  for (final MapEntry(key: name, value: (text, says)) in mistakes.entries) {
    test('$name is a mistake', () {
      expect(checkModScreen(text), contains(says));
    });
  }
}
