// A page of a mod's program over the whole window, drawn from its screen file
// with the values that the program gives.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import '../theme/ui_theme.dart';
import 'mod_screen_view.dart';
import 'mod_screens.dart';

/// Shows [screen] of [screens] with [values], by item and by key, on black.
/// [input] takes the item, the action and the value of each event. Escape and
/// a pad's back button are the action `back` of no item. The values are asked
/// for after each input and each change of [changes].
class ModPage extends StatefulWidget {
  const ModPage({
    super.key,
    required this.screens,
    required this.screen,
    required this.values,
    required this.input,
    this.changes,
  });

  final ModScreens screens;
  final ModScreen screen;
  final Map<String, Map<String, Object>> Function() values;
  final void Function(String item, String action, Object? value) input;
  final Listenable? changes;

  @override
  State<ModPage> createState() => _ModPageState();
}

class _ModPageState extends State<ModPage> {
  final _model = UiModel();
  final _ui = UiReplica();

  String get _name => widget.screen.name;

  @override
  void initState() {
    super.initState();
    _model.open(_name);
    _sync();
    widget.changes?.addListener(_sync);
  }

  @override
  void dispose() {
    widget.changes?.removeListener(_sync);
    super.dispose();
  }

  void _sync() {
    for (final MapEntry(key: item, value: values) in widget.values().entries) {
      for (final MapEntry(:key, :value) in values.entries) {
        _model.set(_name, item, key, value is num ? value.toDouble() : value);
      }
    }
    if (_model.takeDelta() case final delta?) _ui.apply(delta);
  }

  void _input(String item, String action, Object? value) {
    widget.input(item, action, value);
    // The input may have closed the page.
    if (mounted) _sync();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFF000000),
    child: LayoutBuilder(
      builder: (context, c) {
        // A window higher than 16:9 keeps the page at its top.
        final scale = math.min(
          c.maxWidth / uiReferenceWidth,
          c.maxHeight / uiReferenceHeight,
        );
        return Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: uiReferenceWidth * scale,
            height: uiReferenceHeight * scale,
            child: ModScreenView(
              screens: widget.screens,
              screen: widget.screen,
              ui: _ui,
              post: (e) => _input(e.item, e.action, e.value),
              keys: true,
              onBack: () => _input('', 'back', null),
            ),
          ),
        );
      },
    ),
  );
}
