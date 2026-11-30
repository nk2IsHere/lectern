// The popups of both seasons in one look, the menus' popup: S2's popup
// window at S2's dialog box's place with its header and message, and its
// buttons as the menus' popup buttons with the focus look, the upper one
// first. S2's and S1's dialog boxes (DialogBox.lua) and S1's popup of the
// menus (UI_Popup.lua, the pause menu's Main Menu and Exit Game) draw so.
// The game keeps the selection, and the screens' pointer maps move the
// cursor from a drawn button into its hidden one.
import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'bound_parts.dart';
import 'look_places.dart';

/// One button of a popup: its label, whether the game selects it and the
/// hidden agent that the game hit-tests.
typedef PopupButton = ({String label, bool selected, String hit});

/// A popup on one frame of a screen.
final class PopupLook {
  const PopupLook(
    this.c, {
    required this.header,
    required this.message,
    required this.buttons,
    this.alpha = 1,
    this.overlay = 0,
  });

  final UiScreenContext c;
  final String header, message;

  /// The buttons from the top.
  final List<PopupButton> buttons;

  /// The alpha of the window and its parts, and of the overlay that dims
  /// the view behind it.
  final double alpha, overlay;

  /// The centres of the buttons from the top, S2's dialog box's [LOCAL S2
  /// ui_dialogBox.scene].
  static final _places = [lookBoxButtons[1], lookBoxButtons[0]];

  static const _text = Color.fromRGBO(93, 93, 93, 1);

  /// The drawn button [i] in the screen's pixels.
  Rect buttonRect(int i) {
    final p = _places[i];
    return Rect.fromCenter(
      center: c.units.at(p.x, p.y),
      width: c.units.px(UiPopupButtonLook.size.width / uiUnit),
      height: c.units.px(UiPopupButtonLook.size.height / uiUnit),
    );
  }

  /// The pairs of a drawn button and its hidden agent, in shares of the
  /// view.
  List<(Rect, Rect)> pairs() {
    final view = c.units.screen.size;
    Rect shares(Rect r) => Rect.fromLTRB(
      r.left / view.width,
      r.top / view.height,
      r.right / view.width,
      r.bottom / view.height,
    );
    return [
      for (final (i, b) in buttons.take(_places.length).indexed)
        if (BoundAgent(c, b.hit) case final a when a.hasBox)
          (shares(buttonRect(i)), shares(a.box())),
    ];
  }

  /// The popup over the whole screen.
  Widget build() {
    final u = c.units;
    final window = lookRect(u, lookBoxWindow);
    // Texts from the window's centre, as the kit's popup places them.
    double above(double units) => window.center.dy - u.px(units);
    const textWidth = 7.0;
    return UiScale(
      px: u.screen.height / 1080,
      child: Stack(
        children: [
          if (overlay > 0)
            Positioned.fill(
              child: IgnorePointer(
                child: UiImage(
                  'ui_popupOverlay',
                  opacity: overlay,
                  fallback: const Color(0x99000000),
                ),
              ),
            ),
          Positioned.fromRect(
            rect: window,
            child: IgnorePointer(
              child: UiSliceBox(UiSkin.popupWindow, opacity: alpha),
            ),
          ),
          _label(
            header,
            Rect.fromLTRB(
              window.left,
              above(2.1 + 0.3),
              window.right,
              above(1.6),
            ),
            'GameplayDisplayMedium',
            1,
            textWidth,
          ),
          _label(
            message,
            Rect.fromLTRB(window.left, above(1.55), window.right, above(-0.3)),
            'GameplayBodySmall',
            1.1,
            textWidth,
            top: true,
          ),
          for (final (i, b) in buttons.take(_places.length).indexed)
            Positioned.fromRect(
              rect: buttonRect(i),
              child: Opacity(
                opacity: alpha,
                child: _Pressable(
                  builder: (pressed) => UiPopupButtonLook(
                    label: b.label,
                    selected: b.selected,
                    pressed: pressed,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _label(
    String text,
    Rect rect,
    String font,
    double scale,
    double width, {
    bool top = false,
  }) => Positioned.fromRect(
    rect: rect,
    child: IgnorePointer(
      child: Opacity(
        opacity: alpha,
        child: Align(
          alignment: top ? Alignment.topCenter : Alignment.center,
          child: UiText(
            text,
            style: UiTextStyle(font: font, color: _text, glyphScale: scale),
            width: width * uiUnit,
            maxLines: top ? 4 : 1,
          ),
        ),
      ),
    ),
  );
}

/// S1's popup of the menus in the screen `menu`, null while none shows
/// [LOCAL S1 ui_popup.scene, UI_Popup.lua]. The game marks the selected
/// button's label yellow and rolls the cursor over its button.
PopupLook? menuPopupOf(UiScreenContext c) {
  final window = BoundAgent(c, 'ui_popup_window');
  if (!window.shown) return null;
  final buttons = <PopupButton>[];
  for (var i = 1; i <= 3; i++) {
    final b = BoundAgent(c, 'ui_popup_button${i}_button');
    final label = BoundAgent(c, 'ui_popup_button${i}_label');
    if (!b.shown) continue;
    buttons.add((
      label: stripMarkup(label.text).trim(),
      selected: b.rollover || label.color == _yellow,
      hit: b.name,
    ));
  }
  final fill = BoundAgent(c, 'ui_popup_fillBackground');
  return PopupLook(
    c,
    header: stripMarkup(BoundAgent(c, 'ui_popup_header').text).trim(),
    message: stripMarkup(BoundAgent(c, 'ui_popup_message').text).trim(),
    buttons: buttons,
    alpha: window.alpha,
    overlay: fill.shown ? fill.alpha : 0,
  );
}

/// The label colour of S1's selected popup button [LOCAL S1 UI_Popup.lua].
const _yellow = Color(0xFFFFFF00);

/// Whether an item of S1's popup draws in the popup's look in place of the
/// mirror.
bool isMenuPopupItem(String name) => name.startsWith('ui_popup_');

/// Shows [builder]'s pressed look while the pointer is held down on it.
/// The press itself goes on to the game, which takes it in its hidden
/// button.
class _Pressable extends StatefulWidget {
  const _Pressable({required this.builder});

  final Widget Function(bool pressed) builder;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _down = false;

  void _set(bool down) {
    if (down != _down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (_) => _set(true),
    onPointerUp: (_) => _set(false),
    onPointerCancel: (_) => _set(false),
    child: widget.builder(_down),
  );
}
