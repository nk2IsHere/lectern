// The widgets that a mod's screen needs in the place of one of Lectern's: a
// place in the view and the picture of an input.
import 'package:flutter/widgets.dart';

import '../game/ui_input_names.dart';
import '../settings/settings_binding.dart';
import '../settings/settings_controls.dart';
import '../settings/settings_data.dart';
import '../theme/ui_theme.dart';

/// Puts the middle of [child] at the shares [x] and [y] of the space around it,
/// from the top left.
class ModPlace extends StatelessWidget {
  const ModPlace({super.key, required this.x, required this.y, this.child});

  final double x, y;
  final Widget? child;

  @override
  Widget build(BuildContext context) =>
      CustomSingleChildLayout(delegate: _Middle(x, y), child: child);
}

final class _Middle extends SingleChildLayoutDelegate {
  const _Middle(this.x, this.y);

  final double x, y;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) => c.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
    size.width * x - child.width / 2,
    size.height * y - child.height / 2,
  );

  @override
  bool shouldRelayout(_Middle old) => old.x != x || old.y != y;
}

/// The input [name] as the player sees it, a key as a key cap and a button of
/// the mouse or a pad as its picture. A name that is none draws nothing.
class ModInput extends StatelessWidget {
  const ModInput({super.key, required this.name, required this.height});

  final String name;
  final double height;

  @override
  Widget build(BuildContext context) => switch (inputNamed(name)) {
    null => const SizedBox.shrink(),
    // A cap has its best letters at its own size and grows as a whole.
    final UiInput i when i.kind == UiInputKind.key => SizedBox(
      height: height * UiScale.of(context),
      child: FittedBox(
        fit: BoxFit.fitHeight,
        child: UiKeyCap(uiInputLabel(i)),
      ),
    ),
    final UiInput i => UiInputGlyph(i, height: height),
  };
}
