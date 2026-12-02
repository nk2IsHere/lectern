// S2's places for S1's dialog choices, choice timer and dialog boxes: both
// seasons show them in S2's layout. S1's hidden buttons keep their own
// places, where the game hit-tests them, and the screens' pointer maps move
// the cursor that the game receives from a drawn button into its hidden one.
import 'package:flutter/widgets.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import 'bound_parts.dart';

/// A control's place in S2's layout: the centre of its selection box in UI
/// units from the view's centre, y up, and the box's size.
typedef LookPlace = ({double x, double y, double w, double h});

/// S2's four choice buttons, two rows of two in the order of the buttons,
/// and the timer under them [LOCAL S2 ui_dialog.scene, the treasure room's
/// reference route at 33.0 s].
const lookChoices = <LookPlace>[
  (x: -2.5, y: -2.46, w: 4.7, h: 0.7),
  (x: 2.53, y: -2.46, w: 4.7, h: 0.7),
  (x: -2.5, y: -3.25, w: 4.7, h: 0.7),
  (x: 2.53, y: -3.25, w: 4.7, h: 0.7),
];
const lookTimer = (x: -0.06, y: -3.95, w: 8.5, h: 0.3);

/// The places of S1's choice buttons by the buttons that show, [shown] by
/// button. Three choices put the lone one of the lower row in its middle,
/// as S2's odd show chore places it [LOCAL S2 ui_dialog_mouseOddShow.chore].
/// Two choices, which both games give the second and third buttons, sit
/// side by side in the lower row, the third button's on the left, in both
/// seasons ([lookChoicesLevel]). S2's show chore leaves them on two rows
/// [LOCAL S2 ui_dialog_mouseShow.chore], and S1 shows them one under the
/// other at one width [LOCAL S1 ui_dialog.scene, GameDialog.lua SetChoices].
List<LookPlace> lookChoicesFor(List<bool> shown) {
  final n = shown.where((s) => s).length;
  if (lookChoicesLevel(shown)) {
    return [lookChoices[0], lookChoices[3], lookChoices[2], lookChoices[1]];
  }
  if (n == 3 && shown[0] && shown[1] && (shown[2] != shown[3])) {
    final lone = (
      x: -0.06,
      y: lookChoices[2].y,
      w: lookChoices[2].w,
      h: lookChoices[2].h,
    );
    return [lookChoices[0], lookChoices[1], lone, lone];
  }
  return lookChoices;
}

/// Whether [shown] are two choices, which a scene of either season draws
/// side by side at [lookChoicesFor]'s places.
bool lookChoicesLevel(List<bool> shown) =>
    shown.length > 2 &&
    shown[1] &&
    shown[2] &&
    shown.where((s) => s).length == 2;

/// S2's dialog box: its window, its message and its two buttons, the
/// second above the first [LOCAL S2 ui_dialogBox.scene].
const lookBoxWindow = (x: 0.0, y: 0.1, w: 9.04, h: 6.44);
const lookBoxMessage = (x: 0.0, y: 1.0, w: 7.0, h: 0.0);
const lookBoxButtons = <LookPlace>[
  (x: 0.0, y: -1.85, w: 5.0, h: 0.8),
  (x: 0.0, y: -0.85, w: 5.0, h: 0.8),
];

/// Whether [c] shows a scene of S1, whose module file sets `season`: its
/// controls draw at the look's places.
bool inLookPlaces(UiScreenContext c) => c.text('scene', 'season').isNotEmpty;

/// [p]'s box in the screen's pixels, scaled by [sx] and [sy] about its
/// centre.
Rect lookRect(UiUnits u, LookPlace p, {double sx = 1, double sy = 1}) =>
    Rect.fromCenter(
      center: u.at(p.x, p.y),
      width: u.px(p.w * sx),
      height: u.px(p.h * sy),
    );

/// [r] in shares of [view].
Rect _shares(Rect r, Size view) => Rect.fromLTRB(
  r.left / view.width,
  r.top / view.height,
  r.right / view.width,
  r.bottom / view.height,
);

/// A pointer map ([UiPointerMap]) of a screen whose hidden buttons
/// [buttons] draw at the places that [places] gives for the buttons that
/// show: a scene of S1, or one of S2 while [moved] holds for them.
UiPointerMap lookPointerMap(
  List<String> buttons,
  List<LookPlace> Function(List<bool> shown) places, {
  bool Function(List<bool> shown)? moved,
}) => (UiScreen screen, Size view, Offset p) {
  final c = UiScreenContext(screen, (_) {}, units: UiUnits(Offset.zero & view));
  final shown = [for (final b in buttons) BoundAgent(c, b).shown];
  if (!inLookPlaces(c) && !(moved?.call(shown) ?? false)) return null;
  final placed = places(shown);
  final pairs = <(Rect, Rect)>[];
  for (var i = 0; i < buttons.length && i < placed.length; i++) {
    final b = BoundAgent(c, buttons[i]);
    if (!b.shown || !b.hasBox) continue;
    pairs.add((
      _shares(lookRect(c.units, placed[i]), view),
      _shares(b.box(), view),
    ));
  }
  return pointerByRects(pairs, p);
};

/// [a]'s text in the S2 font [font] at [scale], centred in [rect] and
/// wrapped at [width] units, as S2's button draws its text.
Widget lookTextIn(
  BoundAgent a,
  Rect rect, {
  required String font,
  double scale = 1,
  double width = 0,
  Color? color,
  int maxLines = 2,
}) {
  final view = a.c.units.screen.size;
  return Positioned.fromRect(
    rect: rect,
    child: OverflowBox(
      maxWidth: view.width,
      maxHeight: view.height,
      child: Center(
        child: Opacity(
          opacity: (a.alpha * a.n('matAlpha', 1) * a.n('textAlpha', 1)).clamp(
            0.0,
            1.0,
          ),
          child: UiScale(
            px: view.height / 1080 * scale,
            child: UiText(
              a.text,
              style: UiTextStyle(
                font: font,
                color: color ?? a.color,
                shadowColor: const Color(0xCC000000),
                shadowHeight: color == null ? 2 : 0,
              ),
              width: width > 0 ? width * 100 : null,
              maxLines: maxLines,
            ),
          ),
        ),
      ),
    ),
  );
}
