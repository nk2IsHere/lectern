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

  /// The window's padding at its top and bottom, the space between the
  /// header and the message and the space between the message and the
  /// buttons, in UI units.
  static const _pad = 0.45, _headerGap = 0.15, _step = 0.4;

  /// The popup over the whole screen. The buttons keep S2's places and the
  /// window grows up from them to hold the header and the message.
  Widget build() {
    final u = c.units;
    final window = lookRect(u, lookBoxWindow);
    final shown = buttons.take(_places.length).length;
    final first = buttonRect(0), last = buttonRect(shown == 0 ? 0 : shown - 1);
    final pad = u.px(_pad);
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
          Positioned(
            left: window.left,
            width: window.width,
            bottom:
                u.screen.height - (shown == 0 ? first.top : last.bottom + pad),
            child: IgnorePointer(
              child: Opacity(
                opacity: alpha,
                child: UiSliceBox(
                  UiSkin.popupWindow,
                  child: Padding(
                    padding: EdgeInsets.only(top: pad, bottom: pad),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (header.isNotEmpty) ...[
                          _label(header, 'GameplayDisplayMedium', 1, 1),
                          SizedBox(height: u.px(_headerGap)),
                        ],
                        if (message.isNotEmpty)
                          _label(message, 'GameplayBodySmall', 1.1, 4),
                        if (shown > 0) ...[
                          SizedBox(height: u.px(_step)),
                          SizedBox(height: last.bottom - first.top),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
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

  Widget _label(String text, String font, double scale, int lines) => UiText(
    text,
    style: UiTextStyle(font: font, color: _text, glyphScale: scale),
    width: 7 * uiUnit,
    maxLines: lines,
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
  // A popup whose buttons have gone is closing.
  if (buttons.isEmpty) return null;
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
