// The lines of a carousel card whose action is not available, in place of
// its action button. The first line gives the warning and the next the way
// to fix it, after S2's warning glyph (ui_stats_warning).
import 'package:flutter/widgets.dart';

import '../theme/ui_skin.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';

/// The look of a [UiCarouselNote].
enum UiNoteLook {
  /// The glyph and the first line in the warning colour, the next lines
  /// in white.
  glyph,

  /// The look of [glyph] over a dark band with an edge in the warning
  /// colour.
  band,

  /// The lines in the carousel's main button in its locked state, the
  /// glyph in the warning colour.
  button,
}

/// The warning colour, the menus' highlight yellow.
const uiWarningColour = Color(0xFFFFD866);

/// The texture of the warning glyph.
const uiWarningGlyph = 'ui_stats_warning';

/// The lines [text] of a card without an action in the look [look]. The
/// first line says what is wrong and the next ones give the way to fix it.
/// [button] is the main button's slice for [UiNoteLook.button], [width]
/// the width of the lines in reference pixels.
class UiCarouselNote extends StatelessWidget {
  const UiCarouselNote(
    this.text, {
    super.key,
    required this.look,
    required this.button,
    required this.width,
  });

  final String text;
  final UiNoteLook look;
  final UiSlice button;
  final double width;

  static const _first = UiTextStyle(
    font: 'GameplayBodySmall',
    glyphScale: 0.95,
    shadowHeight: 2,
    color: uiWarningColour,
  );
  static const _rest = UiTextStyle(
    font: 'GameplayBodySmall',
    glyphScale: 0.9,
    shadowHeight: 2,
  );

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final nl = text.indexOf('\n');
    final first = nl < 0 ? text : text.substring(0, nl);
    final rest = nl < 0 ? '' : text.substring(nl + 1);
    const glyph = 46.0, gap = 14.0;
    final inButton = look == UiNoteLook.button;
    final lines = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: glyph * px,
          height: glyph * px,
          child: ColorFiltered(
            colorFilter: const ColorFilter.mode(
              uiWarningColour,
              BlendMode.srcIn,
            ),
            child: const UiImage(uiWarningGlyph, fallback: Color(0x00000000)),
          ),
        ),
        SizedBox(width: gap * px),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            UiText(
              first,
              style: inButton
                  ? _first.copyWith(color: const Color(0xFFDDDDDD))
                  : _first,
              align: UiAlign.left,
              width: width - glyph - gap,
              maxLines: 2,
            ),
            if (rest.isNotEmpty) ...[
              SizedBox(height: 4 * px),
              UiText(
                rest,
                style: inButton
                    ? _rest.copyWith(color: const Color(0xFFAAAAAA))
                    : _rest,
                align: UiAlign.left,
                width: width - glyph - gap,
                maxLines: 2,
              ),
            ],
          ],
        ),
      ],
    );
    return switch (look) {
      UiNoteLook.glyph => lines,
      UiNoteLook.band => DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0x99000000),
          border: Border(
            left: BorderSide(color: uiWarningColour, width: 4 * px),
          ),
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16 * px, 12 * px, 32 * px, 12 * px),
          child: lines,
        ),
      ),
      UiNoteLook.button => UiSliceBox(
        button,
        state: 2,
        child: Padding(
          padding: EdgeInsets.fromLTRB(22 * px, 16 * px, 28 * px, 16 * px),
          child: lines,
        ),
      ),
    };
  }
}
