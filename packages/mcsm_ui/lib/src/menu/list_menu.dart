// A list menu of S2 as plain data and its screen. The data is what the
// game's Menu_Add(class, id, label, command) builds, a header, list buttons,
// toggles, sliders and the legend, shown in the pause menu's layout
// [ORACLE ep201 pause and settings menus at 1280x720].
import 'package:flutter/widgets.dart';

import '../settings/settings_bars.dart' show UiBackBar;
import '../theme/ui_focus.dart';
import '../theme/ui_skin.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';
import '../widgets/legend_popup.dart';
import '../widgets/list_items.dart';
import 'row_list.dart';

/// One row of a list menu, named by [id] as the game's menus name theirs.
sealed class UiMenuItem {
  const UiMenuItem(this.id);
  final String id;
}

/// A ListButton.
final class UiMenuButton extends UiMenuItem {
  const UiMenuButton(
    super.id,
    this.label,
    this.onPressed, {
    this.locked = false,
    this.info,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool locked;

  /// What a side menu shows beside the list while the button is selected.
  final UiItemInfo? info;
}

/// The panel beside a side menu's list for its selected button, with a
/// [backdrop] texture behind the screen, an [image] over the texts, a small
/// [heading], a [title] and a [body]. Texts may hold the game's markup.
@immutable
class UiItemInfo {
  const UiItemInfo({
    this.backdrop,
    this.image,
    this.heading = '',
    this.title = '',
    this.body = '',
  });

  final String? backdrop, image;
  final String heading, title, body;
}

/// A ListToggle over [values], [index] the value shown.
final class UiMenuToggle extends UiMenuItem {
  const UiMenuToggle(
    super.id,
    this.label,
    this.values,
    this.index,
    this.onChanged, {
    this.locked = false,
  });
  final String label;
  final List<String> values;
  final int index;
  final ValueChanged<int> onChanged;
  final bool locked;
}

/// A ListSlider, [value] from 0 to 1.
final class UiMenuSlider extends UiMenuItem {
  const UiMenuSlider(super.id, this.label, this.value, this.onChanged);
  final String label;
  final double value;
  final ValueChanged<double> onChanged;
}

/// A text row between the others, such as a section's title.
final class UiMenuText extends UiMenuItem {
  const UiMenuText(super.id, this.text, {this.style = UiStyles.header});
  final String text;
  final UiTextStyle style;
}

/// A list menu with its [header], [items] from the top, the [legend] at the
/// bottom and [onBack] for Escape and the pad's B.
@immutable
class UiMenuPage {
  const UiMenuPage({
    required this.id,
    this.header = '',
    this.items = const [],
    this.legend = const [],
    this.onBack,
    this.focus,
    this.path = const [],
    this.top = UiListLayout.firstItemTop,
  });

  final String id;
  final String header;

  /// The top of the first item in reference pixels. A page with a text over its
  /// items has them lower.
  final double top;

  /// The breadcrumb of the page's way back at the top left, its last part
  /// the page's own name. The [header] stands for it when empty.
  final List<String> path;

  /// The breadcrumb of the way back.
  List<String> get crumbs => path.isEmpty ? [header] : path;
  final List<UiMenuItem> items;
  final List<UiLegendEntry> legend;
  final VoidCallback? onBack;

  /// The item that takes the focus when the page opens. The first button that
  /// is not locked takes it when this is null or no item of the page.
  final String? focus;

  /// The id of the item that takes the focus when the page opens.
  String? get initialFocus =>
      items.where((i) => i.id == focus).firstOrNull?.id ??
      items.whereType<UiMenuButton>().where((b) => !b.locked).firstOrNull?.id;
}

/// The places of the list menu, in reference pixels from the view's top
/// left [ORACLE ep201 pause menu at 1280x720, "Paused" centred at 93, the
/// buttons' borders from 111 every 60 lines, the settings' legend from 816,
/// 981 in reference pixels].
abstract final class UiListLayout {
  static const headerCentreY = 140.0;
  static const firstItemTop = 158.0;
  static const legendLeft = 816.0;
  static const legendTop = 981.0;

  /// The item's height, which is also its pitch.
  static double rowHeight(UiMenuItem i) => switch (i) {
    UiMenuButton() => UiSkin.listButtonSize.height,
    UiMenuToggle() || UiMenuSlider() => UiSkin.wideButtonSize.height,
    UiMenuText() => 0.6 * uiUnit,
  };
}

/// A [UiMenuPage] in S2's list layout, the header centred over a column of
/// rows that scrolls a row at a time when the rows do not fit above the
/// legend.
class UiListMenu extends StatelessWidget {
  const UiListMenu(this.page, {super.key, this.centreX = 960});

  final UiMenuPage page;

  /// The column's centre in reference pixels from the view's left.
  final double centreX;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final focus = page.initialFocus;
    final body = Stack(
      children: [
        if (page.header.isNotEmpty)
          Positioned(
            left: 0,
            width: centreX * 2 * px,
            top: (UiListLayout.headerCentreY - 16) * px,
            child: Center(child: UiHeader(page.header)),
          ),
        Positioned(
          left: 0,
          width: centreX * 2 * px,
          top: page.top * px,
          bottom: (uiReferenceHeight - UiListLayout.legendTop + 20) * px,
          child: UiRowList(
            key: ValueKey(page.id),
            heights: [
              for (final i in page.items) UiListLayout.rowHeight(i) * px,
            ],
            rows: [
              for (final i in page.items)
                Center(child: _row(i, autofocus: i.id == focus)),
            ],
          ),
        ),
        if (page.onBack case final back?)
          UiBackBar(path: page.crumbs, onBack: back),
        if (page.legend.where((e) => !UiBackBar.isBack(e)).toList()
            case final rest when rest.isNotEmpty)
          UiAt(
            left: UiListLayout.legendLeft,
            top: UiListLayout.legendTop,
            child: UiLegend(rest),
          ),
      ],
    );
    return UiInputScope(
      onBack: page.onBack,
      // A page without rows, such as the controls diagram, takes the focus
      // itself: the scope's keys and the pad's Back reach only a focused
      // page.
      child: page.items.isEmpty ? Focus(autofocus: true, child: body) : body,
    );
  }

  Widget _row(UiMenuItem i, {required bool autofocus}) => switch (i) {
    UiMenuButton() => UiListButton(
      key: ValueKey(i.id),
      label: i.label,
      onPressed: i.onPressed,
      locked: i.locked,
      autofocus: autofocus,
    ),
    UiMenuToggle() => UiListToggle(
      key: ValueKey(i.id),
      label: i.label,
      values: i.values,
      index: i.index,
      onChanged: i.onChanged,
      locked: i.locked,
      autofocus: autofocus,
    ),
    UiMenuSlider() => UiListSlider(
      key: ValueKey(i.id),
      label: i.label,
      value: i.value,
      onChanged: i.onChanged,
      autofocus: autofocus,
    ),
    UiMenuText() => UiText(i.text, style: i.style, maxLines: 1),
  };
}
