// S2's legend (the row of button hints under a menu) and its popup window
// (UI_Confirm's DialogBox) [SRC ui_dialogBox.scene, ui_legendButton.prop].
import 'package:flutter/widgets.dart';

import '../theme/ui_focus.dart';
import '../theme/ui_skin.dart';
import '../theme/ui_sounds.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';
import 'list_items.dart';

/// One legend button with [label] after [icon], a season texture such as a
/// key or a pad's face button.
@immutable
class UiLegendEntry {
  const UiLegendEntry(this.label, {this.icon, this.onPressed});

  final String label;
  final String? icon;
  final VoidCallback? onPressed;
}

/// A legend button, 0.56 units high, its text 0.15 units in
/// (`ui_legendButton.prop`'s extents and text offset).
class UiLegendButton extends StatefulWidget {
  const UiLegendButton(this.entry, {super.key});

  final UiLegendEntry entry;

  @override
  State<UiLegendButton> createState() => _UiLegendButtonState();
}

class _UiLegendButtonState extends State<UiLegendButton> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final e = widget.entry;
    final h = 0.56 * uiUnit;
    final pad = 0.15 * uiUnit;
    final icon = 0.32 * uiUnit;
    return MouseRegion(
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: GestureDetector(
        onTap: e.onPressed == null
            ? null
            : () {
                UiTheme.of(context).sounds.play(UiSound.back);
                e.onPressed!();
              },
        child: SizedBox(
          height: h * px,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.centerLeft,
            children: [
              // A texel of the button's 56 rows is a reference pixel.
              Positioned.fill(
                left: -UiSkin.legendFrame * px,
                right: -UiSkin.legendFrame * px,
                top: -UiSkin.legendFrame * px,
                bottom: -UiSkin.legendFrame * px,
                child: UiSliceBox(UiSkin.legendButton, state: _over ? 1 : 0),
              ),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: pad * px),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (e.icon case final i?) ...[
                      SizedBox.square(dimension: icon * px, child: UiImage(i)),
                      SizedBox(width: 0.08 * uiUnit * px),
                    ],
                    UiText(
                      e.label,
                      style: UiStyles.legend.copyWith(
                        color: _over
                            ? const Color(0xFFFFFFFF)
                            : const Color.fromRGBO(255, 255, 255, 0.9),
                      ),
                      align: UiAlign.left,
                      maxLines: 1,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A row of legend buttons, 0.1 units apart.
class UiLegend extends StatelessWidget {
  const UiLegend(this.entries, {super.key});

  final List<UiLegendEntry> entries;

  @override
  Widget build(BuildContext context) {
    final gap = 0.1 * uiUnit * UiScale.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, e) in entries.indexed) ...[
          if (i > 0) SizedBox(width: gap),
          UiLegendButton(e),
        ],
      ],
    );
  }
}

/// One button of a popup.
@immutable
class UiPopupButton {
  const UiPopupButton(this.label, this.onPressed);

  final String label;
  final VoidCallback onPressed;
}

/// S2's popup, the overlay over the whole view and the window with its
/// header, message and up to two buttons. The first button is 0.85 units
/// under the window's centre and the second one a unit lower. [onBack]
/// closes it like the game's cancel.
class UiPopup extends StatelessWidget {
  const UiPopup({
    super.key,
    required this.header,
    required this.message,
    required this.buttons,
    this.onBack,
  });

  final String header, message;
  final List<UiPopupButton> buttons;
  final VoidCallback? onBack;

  static const _text = Color.fromRGBO(93, 93, 93, 1);

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final w = UiSkin.popupWindowSize.width, h = UiSkin.popupWindowSize.height;
    // Places in units from the window's centre, y up.
    double top(double y) => (h / 2 - y * uiUnit) * px;
    return UiInputScope(
      onBack: onBack,
      child: Stack(
        children: [
          const Positioned.fill(
            child: UiImage('ui_popupOverlay', fallback: Color(0x99000000)),
          ),
          Center(
            child: SizedBox(
              width: w * px,
              height: h * px,
              child: UiSliceBox(
                UiSkin.popupWindow,
                fallback: const Color(0xFFDDDDDD),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      top: top(2.1) - 0.3 * uiUnit * px,
                      child: Center(
                        child: UiText(
                          header,
                          style: const UiTextStyle(
                            font: 'GameplayDisplayMedium',
                            color: _text,
                          ),
                          width: 7 * uiUnit,
                          maxLines: 1,
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: top(1.55),
                      child: Center(
                        child: UiText(
                          message,
                          style: const UiTextStyle(
                            font: 'GameplayBodySmall',
                            color: _text,
                            glyphScale: 1.1,
                          ),
                          width: 7 * uiUnit,
                        ),
                      ),
                    ),
                    for (final (i, b) in buttons.take(2).indexed)
                      Positioned(
                        left: (w - UiSkin.popupButtonSize.width) / 2 * px,
                        top:
                            top(-0.85 - i) -
                            UiPopupButtonLook.size.height / 2 * px,
                        child: _PopupButton(b, autofocus: i == 0),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PopupButton extends StatelessWidget {
  const _PopupButton(this.button, {this.autofocus = false});

  final UiPopupButton button;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => UiControl(
    autofocus: autofocus,
    onPressed: button.onPressed,
    stateBuilder: (context, selected, pressed) => UiPopupButtonLook(
      label: button.label,
      selected: selected,
      pressed: pressed,
    ),
  );
}

/// A popup's button: a list button of the menus at the width of S2's popup
/// button, with the menus' focus look.
class UiPopupButtonLook extends StatelessWidget {
  const UiPopupButtonLook({
    super.key,
    required this.label,
    this.selected = false,
    this.pressed = false,
  });

  final String label;
  final bool selected, pressed;

  /// The button's size, S2's popup button's width and a list button's
  /// height.
  static const size = Size(5.12 * uiUnit, 0.9 * uiUnit);

  @override
  Widget build(BuildContext context) => UiListButtonLook(
    label: label,
    selected: selected,
    pressed: pressed,
    width: size.width,
  );
}
