// The main menu's screens. A column of list buttons is at the left over a
// backdrop, as S2's main menu sets its buttons over the key art. A panel at
// the right shows the selected button's episode art, title and description,
// as S2's episode select shows them [ORACLE S2 main menu and episode
// select at 1280x800].
import 'package:flutter/widgets.dart';

import '../theme/ui_focus.dart';
import '../theme/ui_skin.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';
import '../widgets/legend_popup.dart';
import '../widgets/list_items.dart';
import 'list_menu.dart';
import 'row_list.dart';

/// The places of the side menu, in reference pixels from the view's top
/// left.
abstract final class UiSideLayout {
  static const columnCentreX = 470.0;
  static const headerCentreY = 150.0;
  static const firstItemTop = 190.0;
  static const panelLeft = 900.0;
  static const panelTop = 150.0;
  static const panelWidth = 900.0;

  /// The logo panel's box and the region of `ui_imageDefaultFeed` that its
  /// mesh draws, the texture's opaque band of 504 by 260 texels.
  static const logoSize = Size(494, 254);
  static const logoRegion = Rect.fromLTRB(
    4 / 512,
    124 / 512,
    508 / 512,
    384 / 512,
  );
}

/// A side menu over [page], with the column of its rows at the left and its
/// header over them. [backdrop] is the season texture behind everything,
/// which the selected button's own replaces. [logo] is under the column and
/// the selected button's [UiItemInfo] at the right.
class UiSideMenu extends StatefulWidget {
  const UiSideMenu(this.page, {super.key, this.backdrop, this.logo});

  final UiMenuPage page;
  final String? backdrop, logo;

  @override
  State<UiSideMenu> createState() => _UiSideMenuState();
}

class _UiSideMenuState extends State<UiSideMenu> {
  UiItemInfo? _info;

  @override
  void initState() {
    super.initState();
    _info = _initial();
  }

  @override
  void didUpdateWidget(UiSideMenu old) {
    super.didUpdateWidget(old);
    if (old.page.id != widget.page.id) _info = _initial();
  }

  UiItemInfo? _initial() {
    final f = widget.page.initialFocus;
    return widget.page.items
        .whereType<UiMenuButton>()
        .where((b) => b.id == f)
        .firstOrNull
        ?.info;
  }

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final page = widget.page;
    final focus = page.initialFocus;
    final backdrop = _info?.backdrop ?? widget.backdrop;
    final rows = <Widget>[
      for (final i in page.items)
        Center(
          child: switch (i) {
            UiMenuButton() => UiListButton(
              key: ValueKey('${page.id}/${i.id}'),
              label: i.label,
              onPressed: i.onPressed,
              locked: i.locked,
              autofocus: i.id == focus,
              onSelected: () => setState(() => _info = i.info),
            ),
            UiMenuToggle() => UiListToggle(
              key: ValueKey('${page.id}/${i.id}'),
              label: i.label,
              values: i.values,
              index: i.index,
              onChanged: i.onChanged,
              autofocus: i.id == focus,
            ),
            UiMenuSlider() => UiListSlider(
              key: ValueKey('${page.id}/${i.id}'),
              label: i.label,
              value: i.value,
              onChanged: i.onChanged,
            ),
            UiMenuText() => UiText(i.text, style: i.style, maxLines: 1),
          },
        ),
    ];
    // S2's logo panel is the drawn band of its texture, left-aligned under
    // the buttons at about three quarters of their width [ORACLE S2 main
    // menu at 1280x800, where a unit is 74 pixels, the panel 366 by 188
    // pixels 77 reference pixels under buttons 482 pixels wide].
    final logo = switch (widget.logo) {
      final logo? => Padding(
        padding: EdgeInsets.only(top: 0.77 * uiUnit * px),
        child: SizedBox(
          width: UiSkin.listButtonSize.width * px,
          child: Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: UiSideLayout.logoSize.width * px,
              height: UiSideLayout.logoSize.height * px,
              child: UiImage(logo, region: UiSideLayout.logoRegion),
            ),
          ),
        ),
      ),
      null => null,
    };
    return UiInputScope(
      onBack: page.onBack,
      child: Stack(
        children: [
          if (backdrop != null)
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: SizedBox.expand(
                  key: ValueKey(backdrop),
                  child: UiImage(backdrop, cover: true),
                ),
              ),
            ),
          // S2 darkens the left of the key art under its buttons with
          // ui_menuMain_alphaGradient, and a gradient stands in for its
          // texture.
          const Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xCC000000), Color(0x00000000)],
                    stops: [0.25, 0.6],
                  ),
                ),
              ),
            ),
          ),
          if (page.header.isNotEmpty)
            Positioned(
              left: 0,
              width: UiSideLayout.columnCentreX * 2 * px,
              top: (UiSideLayout.headerCentreY - 16) * px,
              child: Center(child: UiHeader(page.header)),
            ),
          Positioned(
            left: 0,
            width: UiSideLayout.columnCentreX * 2 * px,
            top: UiSideLayout.firstItemTop * px,
            // A page without a legend, the main page, keeps its logo panel
            // whole down to the view's bottom.
            bottom: page.legend.isEmpty
                ? 0
                : (uiReferenceHeight - UiListLayout.legendTop + 20) * px,
            child: UiRowList(
              key: ValueKey(page.id),
              heights: [
                for (final i in page.items) UiListLayout.rowHeight(i) * px,
              ],
              rows: rows,
              footer: logo,
            ),
          ),
          // The panel's texts are over the art, and S2's episode select
          // darkens the art behind them. A box decoration takes the pointer
          // in its whole box. The list under it must keep the mouse.
          if (_info case final info? when info.title.isNotEmpty)
            const Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(0.45, -0.55),
                      radius: 0.9,
                      colors: [Color(0x99000000), Color(0x00000000)],
                    ),
                  ),
                ),
              ),
            ),
          if (_info case final info?)
            UiAt(
              left: UiSideLayout.panelLeft,
              top: UiSideLayout.panelTop,
              child: IgnorePointer(child: _Panel(info)),
            ),
          if (page.legend.isNotEmpty)
            UiAt(
              left:
                  UiSideLayout.columnCentreX - UiSkin.listButtonSize.width / 2,
              top: UiListLayout.legendTop,
              child: UiLegend(page.legend),
            ),
        ],
      ),
    );
  }
}

/// The selected item's panel. S2's episode panel has its heading in Gotham
/// over the title in Mojang Bitmap and the description in Gotham Light
/// [ORACLE S2 episode select at 1280x800, "Episode 1" over "HERO IN RESIDENCE"].
class _Panel extends StatelessWidget {
  const _Panel(this.info);

  final UiItemInfo info;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    const w = UiSideLayout.panelWidth;
    return SizedBox(
      width: w * px,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (info.image case final i?)
            SizedBox(
              width: 0.6 * w * px,
              height: 0.3 * w * px,
              child: UiImage(i, cover: true),
            ),
          if (info.heading.isNotEmpty)
            UiText(
              info.heading,
              style: const UiTextStyle(
                font: 'MenuBodyMedium',
                color: Color(0xFF5CE5E5),
                shadowHeight: 2,
              ),
              align: UiAlign.left,
              width: w,
            ),
          if (info.title.isNotEmpty)
            UiText(
              info.title,
              style: UiStyles.title,
              align: UiAlign.left,
              width: w,
            ),
          if (info.body.isNotEmpty) ...[
            SizedBox(height: 0.15 * uiUnit * px),
            UiText(
              info.body,
              style: const UiTextStyle(
                font: 'MenuBodyMedium',
                shadowHeight: 2,
                shadowColor: Color(0xCC000000),
              ),
              align: UiAlign.left,
              width: 0.75 * w,
            ),
          ],
        ],
      ),
    );
  }
}
