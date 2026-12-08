// S2's legend (the row of button hints under a menu) and its popup window
// (UI_Confirm's DialogBox) [SRC ui_dialogBox.scene, ui_legendButton.prop].
import 'package:flutter/widgets.dart';

import '../settings/settings_hints.dart';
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
/// (`ui_legendButton.prop`'s extents and text offset). The keys and a pad
/// reach a button with a [focusNode]. A press while it has the focus
/// presses it.
class UiLegendButton extends StatefulWidget {
  const UiLegendButton(this.entry, {super.key, this.focusNode});

  final UiLegendEntry entry;
  final FocusNode? focusNode;

  @override
  State<UiLegendButton> createState() => _UiLegendButtonState();
}

class _UiLegendButtonState extends State<UiLegendButton> {
  bool _over = false, _focused = false;

  void _press() {
    UiTheme.of(context).sounds.play(UiSound.back);
    widget.entry.onPressed!();
  }

  @override
  Widget build(BuildContext context) {
    final node = widget.focusNode;
    final button = _button(context, lit: _over || _focused);
    if (node == null || widget.entry.onPressed == null) return button;
    return Actions(
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _press();
            return null;
          },
        ),
      },
      child: Focus(
        focusNode: node,
        onFocusChange: (f) {
          if (f) UiTheme.of(context).sounds.play(UiSound.select);
          setState(() => _focused = f);
        },
        child: button,
      ),
    );
  }

  Widget _button(BuildContext context, {required bool lit}) {
    final px = UiScale.of(context);
    final e = widget.entry;
    final h = 0.56 * uiUnit;
    final pad = 0.15 * uiUnit;
    final icon = 0.32 * uiUnit;
    return MouseRegion(
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: GestureDetector(
        onTap: e.onPressed == null ? null : _press,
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
                child: UiSliceBox(UiSkin.legendButton, state: lit ? 1 : 0),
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
                        color: lit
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
  const UiLegend(this.entries, {super.key, this.focused, this.focusNode});

  final List<UiLegendEntry> entries;

  /// The entry that the keys and a pad reach, with [focusNode].
  final UiLegendEntry? focused;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final gap = 0.1 * uiUnit * UiScale.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, e) in entries.indexed) ...[
          if (i > 0) SizedBox(width: gap),
          UiLegendButton(
            e,
            focusNode: identical(e, focused) ? focusNode : null,
          ),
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
/// under the view's centre and the second one a unit lower. The window
/// grows up from the buttons to hold the header and the message. [onBack]
/// closes it like the game's cancel. The first button has the focus. It
/// plays S2's popup sounds when it shows and when it goes
/// [SRC UI_PopupWindow.lua "Widget - Sound Show"]. Its hint line gives
/// Select and [backLabel] for Escape, in place of the page's.
class UiPopup extends StatefulWidget {
  const UiPopup({
    super.key,
    required this.header,
    required this.message,
    required this.buttons,
    this.onBack,
    this.backLabel,
  });

  final String header, message;
  final List<UiPopupButton> buttons;
  final VoidCallback? onBack;
  final String? backLabel;

  @override
  State<UiPopup> createState() => _UiPopupState();
}

class _UiPopupState extends State<UiPopup> {
  UiSounds? _sounds;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_sounds == null) {
      _sounds = UiTheme.of(context).sounds;
      _sounds!.play(UiSound.popupShow);
    }
  }

  @override
  void dispose() {
    _sounds?.play(UiSound.popupHide);
    super.dispose();
  }

  /// The window's padding at its top and bottom, the space between the
  /// header and the message and the space between the message and the
  /// buttons, in units, as the popups in play have them.
  static const _pad = 0.45, _headerGap = 0.15, _step = 0.4;
  static const _text = Color.fromRGBO(93, 93, 93, 1);

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final w = UiSkin.popupWindowSize.width * px;
    final button = UiPopupButtonLook.size * px;
    final shown = widget.buttons.take(2).toList();
    return UiInputScope(
      onBack: widget.onBack,
      child: LayoutBuilder(
        builder: (context, box) {
          final mid = box.biggest.center(Offset.zero);
          // The top of button [i], y down.
          double top(int i) =>
              mid.dy + (0.85 + i) * uiUnit * px - button.height / 2;
          final first = top(0);
          final last = shown.isEmpty ? first : top(shown.length - 1);
          final pad = _pad * uiUnit * px;
          return Stack(
            children: [
              const Positioned.fill(
                child: UiImage('ui_popupOverlay', fallback: Color(0x99000000)),
              ),
              Positioned(
                left: mid.dx - w / 2,
                width: w,
                bottom:
                    box.maxHeight -
                    (shown.isEmpty ? first : last + button.height + pad),
                child: UiSliceBox(
                  UiSkin.popupWindow,
                  fallback: const Color(0xFFDDDDDD),
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: pad),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.header.isNotEmpty) ...[
                          UiText(
                            widget.header,
                            style: const UiTextStyle(
                              font: 'GameplayDisplayMedium',
                              color: _text,
                            ),
                            width: 7 * uiUnit,
                            maxLines: 1,
                          ),
                          SizedBox(height: _headerGap * uiUnit * px),
                        ],
                        if (widget.message.isNotEmpty)
                          UiText(
                            widget.message,
                            style: const UiTextStyle(
                              font: 'GameplayBodySmall',
                              color: _text,
                              glyphScale: 1.1,
                            ),
                            width: 7 * uiUnit,
                          ),
                        if (shown.isNotEmpty) ...[
                          SizedBox(height: _step * uiUnit * px),
                          SizedBox(height: last + button.height - first),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              for (final (i, b) in shown.indexed)
                Positioned(
                  left: mid.dx - button.width / 2,
                  top: top(i),
                  child: _PopupButton(b, autofocus: i == 0),
                ),
              UiHintLine(
                uiPopupHints(
                  back: widget.onBack == null
                      ? null
                      : widget.backLabel ?? 'Back',
                ),
              ),
            ],
          );
        },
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

  /// The margin of our own kit's stone, which S2's popup button has inside
  /// its texture [LOCAL S2's popup at 1920 by 1080, the stone 496 by 74 of
  /// its 512 by 90 box].
  static const _ownInset = EdgeInsets.symmetric(horizontal: 8, vertical: 8);

  @override
  Widget build(BuildContext context) => UiListButtonLook(
    label: label,
    selected: selected,
    pressed: pressed,
    width: size.width,
    inset: UiTheme.of(context).ownButtons ? _ownInset : EdgeInsets.zero,
  );
}
