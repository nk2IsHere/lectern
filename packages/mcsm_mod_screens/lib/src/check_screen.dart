// Finds the mistakes of a screen's text before it draws. rfw itself reports
// most of them only when the widget with the mistake is built.
import 'rfw/model.dart';
import 'rfw/text.dart';
import 'widget_names.dart';

/// The longest text of a screen in characters.
const longestScreen = 1 << 20;

/// The most widgets, lists and maps inside one another in a widget's text.
const deepestScreen = 256;

/// Checks the text of a mod's screen, the content of an `.rfwtxt` file.
/// Returns the first mistake in plain words with its line, or null for a
/// screen that the player can draw.
String? checkModScreen(String text) {
  if (text.length > longestScreen) {
    return 'The file is larger than 1 MB.';
  }
  final RemoteWidgetLibrary library;
  try {
    library = parseLibraryFile(text, sourceIdentifier: _source);
  } on ParserException catch (e) {
    return 'Line ${e.line}, column ${e.column}: ${e.message}.';
  } on StackOverflowError {
    return _tooDeep;
  }
  try {
    _Check(text, library).run();
    return null;
  } on _Mistake catch (e) {
    return e.message;
  }
}

const _source = 'screen';
const _tooDeep = 'The widgets are nested too deeply.';

final class _Mistake implements Exception {
  _Mistake(this.message);
  final String message;
}

final class _Check {
  _Check(this.text, this.library);

  final String text;
  final RemoteWidgetLibrary library;

  /// The arguments of the imported widgets by name.
  final _offered = <String, Set<String>>{};

  /// The screen's own widgets.
  final _own = <String, WidgetDeclaration>{};

  /// The screen's own widgets that each of them uses.
  final _uses = <String, Set<String>>{};

  void run() {
    for (final i in library.imports) {
      switch ('${i.name}') {
        case coreLibrary:
          coreWidgets.forEach((k, v) => _offered.putIfAbsent(k, () => v));
        case lecternLibrary:
          _offered.addAll(lecternWidgets);
        case final other:
          _fail(
            i,
            'There is no library "$other". A screen imports '
            '$coreLibrary and $lecternLibrary',
          );
      }
    }
    for (final w in library.widgets) {
      if (_own.containsKey(w.name)) {
        _fail(w, 'The widget ${w.name} is declared twice');
      }
      _own[w.name] = w;
    }
    if (!_own.containsKey(rootWidget)) {
      throw _Mistake(
        'The screen has no widget "$rootWidget", which the player draws.',
      );
    }
    for (final w in library.widgets) {
      final uses = _uses[w.name] = {};
      _node(w.root, uses);
    }
    for (final w in library.widgets) {
      if (_reaches(w.name, w.name, {})) {
        _fail(w, 'The widget ${w.name} contains itself');
      }
    }
  }

  Never _fail(BlobNode node, String message) {
    final at = node.source?.start.offset;
    throw _Mistake(
      at == null
          ? '$message.'
          : 'Line ${'\n'.allMatches(text.substring(0, at)).length + 1}: '
                '$message.',
    );
  }

  int _depth = 0;

  void _node(Object? node, Set<String> uses) {
    if (++_depth > deepestScreen) throw _Mistake(_tooDeep);
    switch (node) {
      case ConstructorCall():
        _call(node, uses);
      case EventHandler():
        for (final k in node.eventArguments.keys) {
          if (!eventArguments.contains(k)) {
            _fail(
              node,
              'The event "${node.eventName}" has the argument "$k". An '
              'event has item and value',
            );
          }
        }
        _node(node.eventArguments, uses);
      case SetStateHandler():
        _node(node.value, uses);
      case Loop():
        _node(node.input, uses);
        _node(node.output, uses);
      case Switch():
        _node(node.input, uses);
        for (final v in node.outputs.values) {
          _node(v, uses);
        }
      case WidgetBuilderDeclaration():
        _node(node.widget, uses);
      case DynamicMap():
        for (final v in node.values) {
          _node(v, uses);
        }
      case DynamicList():
        for (final v in node) {
          _node(v, uses);
        }
    }
    _depth--;
  }

  void _call(ConstructorCall c, Set<String> uses) {
    if (_own.containsKey(c.name)) {
      uses.add(c.name);
    } else {
      final takes = _offered[c.name];
      if (takes == null) _fail(c, _unknown(c.name));
      for (final k in c.arguments.keys) {
        if (takes.contains(k)) continue;
        _fail(
          c,
          'The widget ${c.name} has no argument "$k". It has '
          '${(takes.toList()..sort()).join(', ')}',
        );
      }
    }
    _node(c.arguments, uses);
  }

  static String _unknown(String name) {
    if (lecternWidgets.containsKey(name)) {
      return 'The widget $name needs "import $lecternLibrary;" at the start '
          'of the file';
    }
    if (coreWidgets.containsKey(name)) {
      return 'The widget $name needs "import $coreLibrary;" at the start of '
          'the file';
    }
    return 'There is no widget $name';
  }

  bool _reaches(String from, String to, Set<String> seen) {
    for (final next in _uses[from]!) {
      if (next == to) return true;
      if (seen.add(next) && _reaches(next, to, seen)) return true;
    }
    return false;
  }
}
