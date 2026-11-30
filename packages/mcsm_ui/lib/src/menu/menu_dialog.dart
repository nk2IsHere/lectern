// A page of buttons as a dialog over the page under it, such as an
// episode's More Options: a centred panel with the page's header and its
// buttons, the page under it dimmed.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../settings/settings_bars.dart' show UiPanelBox;
import '../theme/ui_focus.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';
import '../widgets/list_items.dart';
import 'list_menu.dart';
import 'row_list.dart';

/// [page] as a dialog. Escape, a pad's B and a click beside the panel call
/// its way back.
class UiMenuDialog extends StatelessWidget {
  const UiMenuDialog(this.page, {super.key});

  final UiMenuPage page;

  static const width = 820.0, buttonWidth = 720.0, pad = 40.0;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final focus = page.initialFocus;
    final heights = [
      for (final i in page.items) UiListLayout.rowHeight(i) * px,
    ];
    final rows = heights.fold(0.0, (a, b) => a + b) / px;
    final height = math.min(860.0, rows + 2 * pad + 90);
    return UiInputScope(
      onBack: page.onBack,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: page.onBack,
              child: const ColoredBox(color: Color(0x99000000)),
            ),
          ),
          Center(
            child: SizedBox(
              width: width * px,
              height: height * px,
              child: UiPanelBox(
                child: Padding(
                  padding: EdgeInsets.all(pad * px),
                  child: Column(
                    children: [
                      UiText(
                        page.header,
                        style: UiStyles.header,
                        width: width - 2 * pad,
                        maxLines: 1,
                      ),
                      SizedBox(height: 30 * px),
                      Expanded(
                        child: UiRowList(
                          key: ValueKey(page.id),
                          heights: heights,
                          rows: [
                            for (final i in page.items)
                              Center(child: _row(i, autofocus: i.id == focus)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(UiMenuItem i, {required bool autofocus}) => switch (i) {
    UiMenuButton() => UiListButton(
      key: ValueKey(i.id),
      label: i.label,
      onPressed: i.onPressed,
      locked: i.locked,
      autofocus: autofocus,
      width: buttonWidth,
    ),
    UiMenuText() => UiText(i.text, style: i.style, maxLines: 1),
    _ => const SizedBox.shrink(),
  };
}
