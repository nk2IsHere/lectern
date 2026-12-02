// The remapping rows of the settings. An action's inputs show as their
// labels and S2's glyphs of the mouse and pad buttons, one stone cell per
// slot. The panel shows the overview of a device's actions.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';
import '../widgets/list_items.dart';
import 'settings_controls.dart';
import 'settings_data.dart';

/// The short label of a key, such as `W`, `L Shift` or `Esc`.
String uiKeyLabel(int keyId) {
  final k = LogicalKeyboardKey.findKeyByKeyId(keyId);
  if (k == null) return 'Key ${keyId.toRadixString(16)}';
  return switch (k) {
    LogicalKeyboardKey.space => 'Space',
    LogicalKeyboardKey.escape => 'Esc',
    LogicalKeyboardKey.shiftLeft => 'L Shift',
    LogicalKeyboardKey.shiftRight => 'R Shift',
    LogicalKeyboardKey.controlLeft => 'L Ctrl',
    LogicalKeyboardKey.controlRight => 'R Ctrl',
    LogicalKeyboardKey.altLeft => 'L Alt',
    LogicalKeyboardKey.altRight => 'R Alt',
    LogicalKeyboardKey.metaLeft => 'L Cmd',
    LogicalKeyboardKey.metaRight => 'R Cmd',
    LogicalKeyboardKey.arrowUp => 'Up',
    LogicalKeyboardKey.arrowDown => 'Down',
    LogicalKeyboardKey.arrowLeft => 'Left',
    LogicalKeyboardKey.arrowRight => 'Right',
    LogicalKeyboardKey.backspace => 'Backspace',
    LogicalKeyboardKey.numpadEnter => 'Num Enter',
    _ => k.keyLabel.trim().isEmpty ? k.debugName ?? '?' : k.keyLabel,
  };
}

/// The pad's buttons by [UiInput.code] as the game's prompts show them.
const uiPadLabels = [
  'A',
  'B',
  'X',
  'Y',
  'LB',
  'RB',
  'View',
  'Menu',
  'LS',
  'RS',
  'D-pad Up',
  'D-pad Down',
  'D-pad Left',
  'D-pad Right',
  'LT',
  'RT',
];

/// The text of [input] for the panel's notes.
String uiInputLabel(UiInput input) => switch (input.kind) {
  UiInputKind.key => uiKeyLabel(input.code),
  UiInputKind.mouse => switch (input.code) {
    1 => 'Left Click',
    2 => 'Right Click',
    4 => 'Middle Click',
    _ => 'Mouse ${input.code.bitLength}',
  },
  UiInputKind.pad =>
    input.code < uiPadLabels.length ? uiPadLabels[input.code] : '?',
};

/// S2's glyph textures of the pad's buttons and the mouse's clicks.
const _padGlyphs = {
  0: 'ui_legend_faceButtonDown',
  1: 'ui_legend_faceButtonRight',
  2: 'ui_legend_faceButtonLeft',
  3: 'ui_legend_faceButtonUp',
  4: 'ui_legend_shoulderButtonLeft',
  5: 'ui_legend_shoulderButtonRight',
  UiInput.padLeftTrigger: 'ui_legend_triggerButtonLeft',
  UiInput.padRightTrigger: 'ui_legend_triggerButtonRight',
};
const _mouseGlyphs = {
  1: 'ui_notification_mouseLeftClick',
  2: 'ui_notification_mouseRightClick',
};

/// [input] as S2's glyph where it has one and as its label otherwise,
/// [height] reference pixels high and the label at most [width] wide. A
/// d-pad direction is S2's d-pad with a chevron of the direction. No input
/// draws a dim dash.
class UiInputGlyph extends StatelessWidget {
  const UiInputGlyph(this.input, {super.key, this.height = 44, this.width});

  final UiInput? input;
  final double height;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final i = input;
    final style = UiStyles.rowLabel.copyWith(
      glyphScale: (height / 44 * 0.85).clamp(0.5, 1.0),
    );
    if (i == null) {
      return UiText(
        '-',
        style: style.copyWith(color: const Color(0xFF777777)),
        maxLines: 1,
      );
    }
    final glyph = switch (i.kind) {
      UiInputKind.pad => _padGlyphs[i.code],
      UiInputKind.mouse => _mouseGlyphs[i.code],
      UiInputKind.key => null,
    };
    if (glyph != null) return UiGlyph(glyph, size: height);
    if (i.kind == UiInputKind.pad && i.code >= 10 && i.code <= 13) {
      return SizedBox.square(
        dimension: height * UiScale.of(context),
        child: Stack(
          alignment: Alignment.center,
          children: [
            // The picture marks the vertical axis. A left or right turns
            // it a quarter to mark the horizontal one.
            RotatedBox(
              quarterTurns: i.code >= 12 ? 1 : 0,
              child: UiGlyph('ui_notification_controllerDPad', size: height),
            ),
            Positioned.fill(child: CustomPaint(painter: _DPadArm(i.code - 10))),
          ],
        ),
      );
    }
    return UiText(uiInputLabel(i), style: style, width: width, maxLines: 1);
  }
}

/// The lit arm of S2's d-pad picture for the direction [dir] (0 up,
/// 1 down, 2 left, 3 right), light grey as S1's legend lights the arms of
/// its d-pad. The picture is 46 texels square with an arrow on each
/// vertical arm [LOCAL S1 ui_legend_dPadVertical, S2
/// ui_notification_controllerDPad].
class _DPadArm extends CustomPainter {
  const _DPadArm(this.dir);

  final int dir;

  /// The up arm's lit cells in texels of the picture, inside its frame.
  static const _up = Rect.fromLTWH(18, 5, 10, 10);

  @override
  void paint(Canvas canvas, Size size) {
    final t = size.width / 46;
    final r = switch (dir) {
      0 => _up,
      1 => Rect.fromLTWH(_up.left, 46 - _up.bottom, _up.width, _up.height),
      2 => Rect.fromLTWH(_up.top, _up.left, _up.height, _up.width),
      _ => Rect.fromLTWH(46 - _up.bottom, _up.left, _up.height, _up.width),
    };
    canvas.drawRect(
      Rect.fromLTWH(r.left * t, r.top * t, r.width * t, r.height * t),
      Paint()..color = const Color(0xFFC8C8C8),
    );
  }

  @override
  bool shouldRepaint(_DPadArm old) => old.dir != dir;
}

/// The cells of [setting]'s slots, [width] reference pixels in all. The
/// cell [slot] is framed while [selected], the cell [capturing] waits for
/// its new input and a click on a cell calls [onTap] with its slot.
class UiBindingCells extends StatelessWidget {
  const UiBindingCells(
    this.setting, {
    super.key,
    required this.selected,
    required this.slot,
    required this.capturing,
    required this.onTap,
    this.width = 420,
  });

  final UiSettingBinding setting;
  final bool selected;
  final int slot, capturing;
  final ValueChanged<int> onTap;
  final double width;

  static const _gap = 16.0, _height = 56.0;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final n = setting.slots.length;
    // Two slots share the value's room. One slot keeps a two-slot cell's
    // width.
    final w = (width - _gap) / 2;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < n; i++) ...[
          if (i > 0) SizedBox(width: _gap * px),
          UiPressable(
            onTap: () => onTap(i),
            child: SizedBox(
              width: w * px,
              height: _height * px,
              // The slot in focus has the focus look. The slot that waits
              // for its input is dark with the frame, under its pulsing
              // text.
              child: UiStoneBox(
                state: i == capturing
                    ? UiStone.darkFramed
                    : selected && i == slot
                    ? UiStone.selected
                    : UiStone.normal,
                child: Center(
                  child: i == capturing
                      ? const _Waiting()
                      : UiInputGlyph(
                          setting.slots[i],
                          height: 40,
                          width: w - 16,
                        ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// The text of a cell that waits for its input, pulsing.
class _Waiting extends StatefulWidget {
  const _Waiting();

  @override
  State<_Waiting> createState() => _WaitingState();
}

class _WaitingState extends State<_Waiting>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: 0.35, end: 1.0).animate(_pulse),
    child: UiText(
      'Press...',
      style: UiStyles.rowLabel.copyWith(
        glyphScale: 0.85,
        color: const Color(0xFFFFD866),
      ),
      maxLines: 1,
    ),
  );
}

/// The actions of [rows] in two columns, each with its label and its
/// inputs, the row [focus] brighter, for the panel's example.
class UiBindingsOverview extends StatelessWidget {
  const UiBindingsOverview(this.rows, {super.key, this.focus});

  final List<UiSettingBinding> rows;
  final String? focus;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final px = UiScale.of(context);
      final half = (rows.length + 1) ~/ 2;
      final line = c.maxHeight / (half + 0.5);
      final glyph = (line / px * 0.72).clamp(16.0, 34.0);
      final column = c.maxWidth / 2 / px - 24;
      Widget entry(UiSettingBinding r) {
        final on = r.id == focus;
        return SizedBox(
          height: line,
          child: Row(
            children: [
              SizedBox(width: 12 * px),
              UiText(
                r.label,
                style: UiStyles.rowLabel.copyWith(
                  glyphScale: 0.7,
                  color: on ? const Color(0xFFFFD866) : const Color(0xFFBBBBBB),
                ),
                align: UiAlign.left,
                width: column * 0.56,
                maxLines: 1,
              ),
              for (final s in r.slots) ...[
                SizedBox(width: 6 * px),
                SizedBox(
                  width: column * (r.slots.length > 1 ? 0.2 : 0.4) * px,
                  child: Center(
                    child: UiInputGlyph(
                      s,
                      height: glyph,
                      width: column * (r.slots.length > 1 ? 0.2 : 0.4),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      }

      return Padding(
        padding: EdgeInsets.only(top: line / 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final part in [rows.take(half), rows.skip(half)])
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [for (final r in part) entry(r)],
                ),
              ),
          ],
        ),
      );
    },
  );
}
