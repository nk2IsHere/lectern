// The lines of a carousel card whose action is not available, in place of
// its action button. The first line gives the warning and the next the way
// to fix it, after S2's warning glyph (ui_stats_warning), over a dark band.
import 'package:flutter/widgets.dart';

import '../theme/ui_skin.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';

/// The warning colour, the menus' highlight yellow.
const uiWarningColour = Color(0xFFFFD866);

/// The texture of the warning glyph.
const uiWarningGlyph = 'ui_stats_warning';

/// The lines [text] of a card without an action. The first line says what
/// is wrong and the next ones give the way to fix it. [width] is the width
/// of the band in reference pixels. A note that does not [warn], such as
/// an episode that waits for its conversion, has no glyph and the menus'
/// grey in place of the warning colour.
class UiCarouselNote extends StatelessWidget {
  const UiCarouselNote(
    this.text, {
    super.key,
    required this.width,
    this.warn = true,
  });

  final String text;
  final double width;
  final bool warn;

  static const _calm = Color(0xFFBBBBBB);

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
    const glyph = 46.0, gap = 14.0, edge = 4.0, left = 16.0, right = 24.0;
    final colour = warn ? uiWarningColour : _calm;
    final lines = width - edge - left - right - (warn ? glyph + gap : 0);
    // The band keeps its width whatever the lines' length. A line drawn at
    // a small scale can be a few pixels wider than it measures.
    return SizedBox(
      width: width * px,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0x99000000),
          border: Border(
            left: BorderSide(color: colour, width: edge * px),
          ),
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(left * px, 12 * px, right * px, 12 * px),
          child: Row(
            children: [
              if (warn) ...[
                SizedBox(
                  width: glyph * px,
                  height: glyph * px,
                  child: const ColorFiltered(
                    colorFilter: ColorFilter.mode(
                      uiWarningColour,
                      BlendMode.srcIn,
                    ),
                    child: UiImage(uiWarningGlyph, fallback: Color(0x00000000)),
                  ),
                ),
                SizedBox(width: gap * px),
              ],
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  UiText(
                    first,
                    style: _first.copyWith(
                      color: warn ? uiWarningColour : const Color(0xFFFFFFFF),
                    ),
                    align: UiAlign.left,
                    width: lines,
                    maxLines: 2,
                  ),
                  if (rest.isNotEmpty) ...[
                    SizedBox(height: 4 * px),
                    UiText(
                      rest,
                      style: _rest,
                      align: UiAlign.left,
                      width: lines,
                      maxLines: 2,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
