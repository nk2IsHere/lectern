// The parts of the settings screen around its rows: the breadcrumb, the tab
// bar with the shoulder buttons' glyphs, the pixel scrollbar, the panel's
// stone box and the open dropdown's list.
import 'package:flutter/widgets.dart';

import '../theme/ui_focus.dart';
import '../theme/ui_skin.dart';
import '../theme/ui_sounds.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';
import '../widgets/legend_popup.dart';
import '../widgets/list_items.dart';
import 'settings_controls.dart';
import 'settings_screen.dart' show UiSettingsLayout;

const _bright = Color(0xFFFFFFFF);
const _dim = Color(0xFF9A9A9A);

/// The way back at the top left: S2's back icon, the key or pad button that
/// goes back and the [path] from the root, its last part bright. The mouse
/// over it shows S2's legend frame. A click goes back unless the game
/// receives the pointer ([external]).
class UiBreadcrumb extends StatefulWidget {
  const UiBreadcrumb(
    this.path, {
    super.key,
    required this.onBack,
    this.padGlyphs = false,
    this.external = false,
  });

  final List<String> path;
  final VoidCallback onBack;
  final bool padGlyphs;

  /// The game receives the pointer: the crumb draws its hover from the
  /// mouse but leaves the click to the game.
  final bool external;

  @override
  State<UiBreadcrumb> createState() => _UiBreadcrumbState();
}

class _UiBreadcrumbState extends State<UiBreadcrumb> {
  bool _over = false, _down = false;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final path = widget.path;
    return MouseRegion(
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.external ? null : widget.onBack,
        child: UiPressedLook(
          pressed: _down,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              if (_over)
                Positioned.fill(
                  left: -12 * px,
                  right: -12 * px,
                  top: -8 * px,
                  bottom: -8 * px,
                  child: const UiSliceBox(UiSkin.legendButton, state: 1),
                ),
              SizedBox(
                height: 56 * px,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const UiGlyph('ui_legend_backIcon', size: 40),
                    SizedBox(width: 10 * px),
                    if (widget.padGlyphs)
                      const UiGlyph('ui_legend_faceButtonRight', size: 36)
                    else
                      const UiKeyCap('Esc', height: 36),
                    SizedBox(width: 18 * px),
                    for (final (i, part) in path.indexed) ...[
                      if (i > 0) ...[
                        SizedBox(width: 12 * px),
                        UiText(
                          '/',
                          style: UiStyles.rowLabel.copyWith(color: _dim),
                          maxLines: 1,
                        ),
                        SizedBox(width: 12 * px),
                      ],
                      UiText(
                        part,
                        style: UiStyles.rowLabel.copyWith(
                          color: i == path.length - 1 || _over ? _bright : _dim,
                        ),
                        maxLines: 1,
                      ),
                    ],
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

/// The tabs in a row between the glyphs of the keys or the pad's shoulder
/// buttons that switch them. The shown tab is S2's stone button, the one
/// under the mouse its selection, the others plain text between thin
/// separators. A click on a glyph calls [onStep].
class UiTabBar extends StatefulWidget {
  const UiTabBar({
    super.key,
    required this.labels,
    required this.index,
    required this.onTab,
    required this.onStep,
    this.padGlyphs = false,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onTab;
  final ValueChanged<int> onStep;
  final bool padGlyphs;

  static const height = 60.0, pad = 28.0;

  @override
  State<UiTabBar> createState() => _UiTabBarState();
}

class _UiTabBarState extends State<UiTabBar> {
  int _over = -1, _down = -1;

  Widget _glyph(int step) {
    final glyph = widget.padGlyphs
        ? UiGlyph(
            step < 0
                ? 'ui_carouselTab_shoulderButtonLeft'
                : 'ui_carouselTab_shoulderButtonRight',
            size: 52,
            region: const Rect.fromLTRB(8 / 64, 8 / 64, 56 / 64, 56 / 64),
          )
        : UiGlyph(
            step < 0
                ? 'ui_carouselTab_shoulderButtonMouseLeft'
                : 'ui_carouselTab_shoulderButtonMouseRight',
            size: 52,
            region: const Rect.fromLTRB(8 / 64, 8 / 64, 56 / 64, 56 / 64),
          );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => widget.onStep(step),
      child: glyph,
    );
  }

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final h = UiTabBar.height * px;
    final children = <Widget>[_glyph(-1), SizedBox(width: 16 * px)];
    for (final (i, label) in widget.labels.indexed) {
      final shown = i == widget.index;
      final over = _over == i;
      if (i > 0) {
        final quiet = !shown && i - 1 != widget.index;
        children.add(
          SizedBox(
            width: 10 * px,
            height: h,
            child: Center(
              child: Container(
                width: 2 * px,
                height: 30 * px,
                color: quiet
                    ? const Color(0x55FFFFFF)
                    : const Color(0x00000000),
              ),
            ),
          ),
        );
      }
      final text = UiText(
        label,
        style: UiStyles.rowLabel.copyWith(
          color: shown || over ? _bright : const Color(0xFFAAAAAA),
        ),
        maxLines: 1,
      );
      children.add(
        MouseRegion(
          onEnter: (_) => setState(() => _over = i),
          onExit: (_) => setState(() => _over = -1),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _down = i),
            onTapCancel: () => setState(() => _down = -1),
            onTapUp: (_) => setState(() => _down = -1),
            onTap: () => widget.onTab(i),
            child: UiPressedLook(
              pressed: _down == i,
              child: SizedBox(
                height: h,
                child: shown || over
                    ? UiStoneBox(
                        state: over && !shown
                            ? UiStone.selected
                            : UiStone.normal,
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: UiTabBar.pad * px,
                          ),
                          child: Center(widthFactor: 1, child: text),
                        ),
                      )
                    : Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: UiTabBar.pad * px,
                        ),
                        child: Center(widthFactor: 1, child: text),
                      ),
              ),
            ),
          ),
        ),
      );
    }
    children
      ..add(SizedBox(width: 16 * px))
      ..add(_glyph(1));
    return SizedBox(
      height: h,
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}

/// A thin pixel scrollbar of [controller]'s list: a dark track and a grey
/// thumb with Minecraft's light and dark edges. It draws nothing while the
/// list fits.
class UiScrollbar extends StatelessWidget {
  const UiScrollbar(this.controller, {super.key, this.metrics});

  final ScrollController controller;

  /// Notifies when the list's size changes, which [controller] does not.
  final Listenable? metrics;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([controller, ?metrics]),
    builder: (context, _) {
      final p = controller.positions.lastOrNull;
      if (p == null) return const SizedBox.shrink();
      if (!p.hasContentDimensions || p.maxScrollExtent <= 0) {
        return const SizedBox.shrink();
      }
      return CustomPaint(
        painter: _ScrollbarPainter(
          p.pixels / p.maxScrollExtent,
          p.viewportDimension / (p.viewportDimension + p.maxScrollExtent),
        ),
        size: Size.infinite,
      );
    },
  );
}

class _ScrollbarPainter extends CustomPainter {
  _ScrollbarPainter(this.at, this.share);

  final double at, share;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0x99000000),
    );
    final h = (size.height * share).clamp(size.width * 3, size.height);
    final top = (size.height - h) * at.clamp(0.0, 1.0);
    final thumb = Rect.fromLTWH(0, top, size.width, h);
    final e = size.width / 5;
    canvas
      ..drawRect(thumb, Paint()..color = const Color(0xFF555555))
      ..drawRect(
        Rect.fromLTRB(thumb.left, thumb.top, thumb.right - e, thumb.bottom - e),
        Paint()..color = const Color(0xFFC6C6C6),
      )
      ..drawRect(
        Rect.fromLTRB(
          thumb.left + e,
          thumb.top + e,
          thumb.right - e,
          thumb.bottom - e,
        ),
        Paint()..color = const Color(0xFF8B8B8B),
      );
  }

  @override
  bool shouldRepaint(_ScrollbarPainter old) =>
      old.at != at || old.share != share;
}

/// The panel's box: S2's dark backing of its stats tabs under a black
/// frame with a light inner edge, Minecraft's raised panel.
class UiPanelBox extends StatelessWidget {
  const UiPanelBox({super.key, required this.child, this.opaque = false});

  final Widget child;

  /// The backing is black and hides what is under the box.
  final bool opaque;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return CustomPaint(
      foregroundPainter: _FramePainter(4 * px, raised: true),
      child: Stack(
        children: [
          if (opaque)
            const Positioned.fill(child: ColoredBox(color: Color(0xFF000000)))
          else
            // S2's stats tab backing, black at 0.7 alpha.
            const Positioned.fill(
              child: UiImage(
                'ui_stats_tabBackground',
                fallback: Color(0xB3000000),
              ),
            ),
          Positioned.fill(child: child),
        ],
      ),
    );
  }
}

/// A sunken box for the panel's example, black with a dark frame.
class UiInsetBox extends StatelessWidget {
  const UiInsetBox({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return CustomPaint(
      foregroundPainter: _FramePainter(3 * px, raised: false),
      child: ClipRect(
        child: ColoredBox(color: const Color(0xFF000000), child: child),
      ),
    );
  }
}

/// A black frame [w] wide with a thin light line inside it on every side,
/// lighter for a [raised] box.
class _FramePainter extends CustomPainter {
  _FramePainter(this.w, {required this.raised});

  final double w;
  final bool raised;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas
      ..drawRect(
        r.deflate(w / 2),
        Paint()
          ..color = const Color(0xFF000000)
          ..style = PaintingStyle.stroke
          ..strokeWidth = w,
      )
      ..drawRect(
        r.deflate(w * 1.25),
        Paint()
          ..color = raised ? const Color(0x50FFFFFF) : const Color(0x30FFFFFF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = w / 2,
      );
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.w != w || old.raised != raised;
}

/// The list of an open dropdown, one plain dark grey panel under the field
/// and as wide as it, which hides the rows under it. Each value is plain
/// text, and the focused one has the selection's yellow frame. The keys
/// move the focus over the values, Enter picks one and Escape closes the
/// list.
class UiDropdownList extends StatelessWidget {
  const UiDropdownList({
    super.key,
    required this.values,
    required this.index,
    required this.onPick,
    required this.onClose,
    this.width = UiMetrics.value,
  });

  final List<String> values;
  final int index;
  final ValueChanged<int> onPick;
  final VoidCallback onClose;
  final double width;

  static const rowHeight = 48.0;

  /// The panel's grey and its frame.
  static const grey = Color(0xFF2E2E2E), edge = Color(0xFF000000);

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return FocusScope(
      autofocus: true,
      child: UiInputScope(
        onBack: onClose,
        child: Container(
          width: width * px,
          padding: EdgeInsets.all(4 * px),
          decoration: BoxDecoration(
            color: grey,
            border: Border.all(color: edge, width: 3 * px),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, v) in values.indexed)
                UiControl(
                  autofocus: i == index,
                  pressSound: UiSound.select,
                  onPressed: () => onPick(i),
                  builder: (context, selected) => Container(
                    width: (width - 14) * px,
                    height: rowHeight * px,
                    padding: EdgeInsets.only(left: 14 * px),
                    alignment: Alignment.centerLeft,
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: selected
                            ? const Color(0xFFFFFF88)
                            : const Color(0x00000000),
                        width: 3 * px,
                      ),
                    ),
                    child: UiLift(
                      child: UiText(
                        v,
                        style: UiStyles.rowLabel.copyWith(
                          glyphScale: 0.85,
                          color: selected ? _bright : const Color(0xFFBBBBBB),
                        ),
                        align: UiAlign.left,
                        width: width - 50,
                        maxLines: 1,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The way back of a page at the top left, where every page of the menus
/// has it: the back glyphs and the breadcrumb of [path], answered by
/// [onBack] with S2's back sound.
class UiBackBar extends StatelessWidget {
  const UiBackBar({
    super.key,
    required this.path,
    required this.onBack,
    this.padGlyphs = false,
  });

  final List<String> path;
  final VoidCallback onBack;
  final bool padGlyphs;

  /// True for the legend entry of the way back, which the bar replaces.
  static bool isBack(UiLegendEntry e) => e.icon == 'ui_legend_backIcon';

  @override
  Widget build(BuildContext context) => UiAt(
    left: UiSettingsLayout.left,
    top: UiSettingsLayout.crumbTop,
    child: UiBreadcrumb(
      path,
      padGlyphs: padGlyphs,
      onBack: () {
        UiTheme.of(context).sounds.play(UiSound.back);
        onBack();
      },
    ),
  );
}
