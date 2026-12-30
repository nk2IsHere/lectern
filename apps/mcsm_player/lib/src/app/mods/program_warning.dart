// The page that asks before a mod with a program of its own is added or
// turned on.
import 'package:flutter/widgets.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show PlayerMod;
import 'package:mcsm_ui/mcsm_ui.dart';

import 'program_state.dart';

/// The question of the page: the mod, what the player gets to know of it, the
/// word on the button and what the answers do.
typedef ProgramQuestion = ({
  PlayerMod mod,
  String about,
  String yes,
  VoidCallback onYes,
});

/// The id of the page in the menu.
const programPageId = 'settings:program';

/// The warning about [mod], with [about] above it. The page's two buttons are
/// the rows of its list below.
class ProgramWarning extends StatelessWidget {
  const ProgramWarning(this.mod, {super.key, this.about = ''});

  final PlayerMod mod;
  final String about;

  /// The place of the panel and of the first button, in reference pixels from
  /// the top. Both buttons end above the hints, else the list would scroll.
  static const _top = 176.0, _height = 572.0;
  static const buttonsTop = _top + _height + 24;
  static const _width = 1240.0, _pad = 48.0;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    // A narrow window keeps the panel inside it.
    final room = UiScale.widthOf(context) - 96;
    final width = room < _width ? room : _width;
    final text = width - 2 * _pad;
    Widget line(String t, {Color color = _text, int lines = 0}) => UiText(
      t,
      maxLines: lines,
      style: _body.copyWith(color: color),
      align: UiAlign.left,
      width: text,
    );
    Widget gap(double h) => SizedBox(height: h * px);
    final author = mod.author.isEmpty
        ? 'nobody named'
        : plainMarkup(mod.author);
    return IgnorePointer(
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.only(top: _top * px),
          child: SizedBox(
            width: width * px,
            height: _height * px,
            child: UiPanelBox(
              child: Padding(
                padding: EdgeInsets.all(_pad * px),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    UiText(
                      programTitle,
                      style: _title,
                      align: UiAlign.left,
                      width: text,
                      maxLines: 1,
                    ),
                    gap(24),
                    line(about, color: _faint, lines: 3),
                    gap(28),
                    line(programCan),
                    gap(14),
                    line(programUnchecked),
                    gap(14),
                    line(programTrust),
                    const Spacer(),
                    line('Made by: $author', lines: 1),
                    gap(6),
                    line(
                      'The name comes from the mod. Lectern has not checked it.',
                      color: _yellow,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const _text = Color(0xFFEEEEEE);
  static const _faint = Color(0xFFAAAAAA);
  static const _yellow = Color(0xFFFFD866);
  static const _title = UiTextStyle(
    font: 'GameplayDisplayLarge',
    shadowHeight: 4,
    shadowColor: Color(0xFF000000),
  );
  static const _body = UiTextStyle(
    font: 'GameplayBodySmall',
    glyphScale: 1.15,
    shadowHeight: 2,
    shadowColor: Color(0xFF000000),
  );
}
