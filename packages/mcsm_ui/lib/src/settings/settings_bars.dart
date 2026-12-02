// The parts of the settings screen around its rows: the breadcrumb, the tab
// bar with the shoulder buttons' glyphs, the pixel scrollbar, the panel's
// stone box and the open dropdown's list.
import 'dart:math' as math;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import '../menu/strip_arrow.dart' show UiArrowButton;
import '../theme/ui_focus.dart';
import '../theme/ui_skin.dart';
import '../theme/ui_sounds.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';
import '../widgets/legend_popup.dart';
import '../widgets/list_items.dart';
import 'settings_controls.dart';
import 'settings_data.dart';
import 'settings_hints.dart';
import 'settings_screen.dart' show UiSettingsLayout;

const _bright = Color(0xFFFFFFFF);
const _dim = Color(0xFF9A9A9A);

/// The way back at the top left: S2's back icon and the [path] from the
/// root, its last part bright. The mouse over it shows the focus look. A
/// click goes back unless the game receives the pointer ([external]).
class UiBreadcrumb extends StatefulWidget {
  const UiBreadcrumb(
    this.path, {
    super.key,
    required this.onBack,
    this.external = false,
  });

  final List<String> path;
  final VoidCallback onBack;

  /// The game receives the pointer: the crumb draws its hover from the
  /// mouse but leaves the click to the game.
  final bool external;

  @override
  State<UiBreadcrumb> createState() => _UiBreadcrumbState();
}

class _UiBreadcrumbState extends State<UiBreadcrumb> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final path = widget.path;
    return MouseRegion(
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: UiPressable(
        onTap: widget.external ? null : widget.onBack,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // The focus look, as far from the arrow as from the path's end.
            if (_over)
              Positioned.fill(
                left: -_pad * px,
                right: -_pad * px,
                child: const UiFocusFrame(on: true, child: SizedBox.expand()),
              ),
            SizedBox(
              height: 56 * px,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const UiGlyph('ui_legend_backIcon', size: 40),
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
    );
  }

  static const _pad = 14.0;
}

/// The tabs in a row between the arrows, or the pad's shoulder buttons,
/// that switch them, as plain text between thin separators, which show
/// beside every tab. The shown tab
/// is bright with a yellow line under it. The one under the mouse is
/// bright on the focus look's grey with a faint line. A click on an arrow
/// calls [onStep].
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
  int _over = -1;

  /// The arrow that switches to the tab on [step]'s side with the input
  /// that does it outside it. The input is Q or E, or a pad's shoulder
  /// button while a pad plays.
  Widget _glyph(int step) {
    final px = UiScale.of(context);
    final arrow = UiArrowButton(
      side: step,
      onPressed: () => widget.onStep(step),
      block: 3,
      width: 40,
      height: UiTabBar.height,
    );
    final hint = UiPressable(
      onTap: () => widget.onStep(step),
      child: UiHintGlyph(
        widget.padGlyphs
            ? UiInput.pad(step < 0 ? 4 : 5)
            : UiInput.key(
                (step < 0 ? LogicalKeyboardKey.keyQ : LogicalKeyboardKey.keyE)
                    .keyId,
              ),
      ),
    );
    final gap = SizedBox(width: 6 * px);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: step < 0 ? [hint, gap, arrow] : [arrow, gap, hint],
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
        children.add(
          SizedBox(
            width: 10 * px,
            height: h,
            child: Center(
              child: Container(
                width: 2 * px,
                height: 30 * px,
                color: const Color(0x55FFFFFF),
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
      final cell = Padding(
        padding: EdgeInsets.symmetric(horizontal: UiTabBar.pad * px),
        child: Center(widthFactor: 1, child: text),
      );
      children.add(
        MouseRegion(
          onEnter: (_) => setState(() => _over = i),
          onExit: (_) => setState(() => _over = -1),
          child: UiPressable(
            onTap: () => widget.onTab(i),
            child: SizedBox(
              height: h,
              // The tab under the mouse takes the focus look's grey fill and
              // a faint line, which the shown tab has in yellow.
              child: Stack(
                children: [
                  Positioned.fill(
                    child: AnimatedOpacity(
                      opacity: over ? 1 : 0,
                      duration: UiMotion.of(const Duration(milliseconds: 90)),
                      child: const ColoredBox(color: UiFocusFrame.fill),
                    ),
                  ),
                  cell,
                  Positioned(
                    left: UiTabBar.pad * px,
                    right: UiTabBar.pad * px,
                    bottom: 8 * px,
                    height: 4 * px,
                    child: AnimatedContainer(
                      duration: UiMotion.of(const Duration(milliseconds: 120)),
                      color: shown
                          ? UiFocusFrame.frame
                          : over
                          ? const Color(0x66FFFFFF)
                          : const Color(0x00FFFFFF),
                    ),
                  ),
                ],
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

/// The list of a dropdown's [values] under its field, as wide as the
/// field: plain values on a dark grey panel, the value set bright and the
/// focused one with the focus look. It unfolds downward from the field and
/// folds back before a pick or a close takes effect. The keys move the
/// focus over the values, Enter picks one and Escape closes the list.
class UiDropdownList extends StatefulWidget {
  const UiDropdownList({
    super.key,
    required this.values,
    required this.index,
    required this.onPick,
    required this.onClose,
    this.onFocus,
    this.disabled = const [],
    this.upward = false,
    this.maxHeight,
    this.width = UiMetrics.value,
  });

  final List<String> values;

  /// The values that take no pick, by index: they show the disabled look
  /// and answer a press with the locked sound. Missing ones take a pick.
  final List<bool> disabled;
  final int index;
  final ValueChanged<int> onPick;
  final VoidCallback onClose;

  /// Receives the index of the value that takes the focus.
  final ValueChanged<int>? onFocus;

  /// The list unfolds upward from above its field.
  final bool upward;

  /// The most room in reference pixels the list may take. A longer list
  /// scrolls, fades at its hidden ends and keeps the focused value in view.
  final double? maxHeight;
  final double width;

  static const rowHeight = 48.0;

  /// The room in reference pixels between a field's box and its stone's
  /// edge on every side.
  static const inset = 8.0;

  /// The room in reference pixels between a field's box and the start of
  /// its value, the same as the list's values below it have: the list's
  /// inset, frame, padding and text padding.
  static const textLeft = inset + _frame + _padding + _textPadding;
  static const _frame = 3.0, _padding = 4.0, _textPadding = 14.0;

  /// The height in reference pixels of a list of [count] values.
  static double heightOf(int count) =>
      count * rowHeight + 2 * (_frame + _padding);

  /// The panel's grey and its frame.
  static const grey = Color(0xFF2E2E2E), edge = Color(0xFF000000);

  @override
  State<UiDropdownList> createState() => _UiDropdownListState();
}

class _UiDropdownListState extends State<UiDropdownList>
    with SingleTickerProviderStateMixin {
  late final _open = AnimationController(
    vsync: this,
    duration: UiMotion.of(const Duration(milliseconds: 140)),
    reverseDuration: UiMotion.of(const Duration(milliseconds: 110)),
  )..forward();
  bool _closing = false;
  ScrollController? _scroll;

  @override
  void dispose() {
    _open.dispose();
    _scroll?.dispose();
    super.dispose();
  }

  /// The values in a box of [room] reference pixels that scrolls, opened
  /// with the set value in view and faded where values are hidden.
  Widget _scrolled(Widget values, double room, double px) {
    final rows = UiDropdownList.rowHeight;
    final scroll = _scroll ??= ScrollController(
      initialScrollOffset: math.max(0.0, (widget.index + 1) * rows - room) * px,
    );
    return SizedBox(
      height: room * px,
      child: ListenableBuilder(
        listenable: scroll,
        builder: (context, child) {
          final p = scroll.positions.lastOrNull;
          final sized = p != null && p.hasContentDimensions;
          final above = sized && p.pixels > 1;
          final below = sized && p.pixels < p.maxScrollExtent - 1;
          return ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (r) => LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: const [
                Color(0x00FFFFFF),
                Color(0xFFFFFFFF),
                Color(0xFFFFFFFF),
                Color(0x00FFFFFF),
              ],
              stops: [0, above ? 0.12 : 0, below ? 0.88 : 1, 1],
            ).createShader(r),
            child: child,
          );
        },
        child: SingleChildScrollView(controller: scroll, child: values),
      ),
    );
  }

  bool _off(int i) => i < widget.disabled.length && widget.disabled[i];

  void _fold(VoidCallback then) {
    if (_closing) return;
    _closing = true;
    _open.reverse().whenCompleteOrCancel(then);
  }

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final w = widget.width;
    return FocusScope(
      autofocus: true,
      child: UiInputScope(
        onBack: () => _fold(widget.onClose),
        child: AnimatedBuilder(
          animation: _open,
          builder: (context, child) {
            final t = Curves.easeOut.transform(_open.value);
            return Opacity(
              opacity: t,
              child: ClipRect(
                child: Align(
                  alignment: widget.upward
                      ? Alignment.bottomCenter
                      : Alignment.topCenter,
                  heightFactor: t,
                  child: child,
                ),
              ),
            );
          },
          child: Container(
            width: w * px,
            padding: EdgeInsets.all(UiDropdownList._padding * px),
            decoration: BoxDecoration(
              color: UiDropdownList.grey,
              border: Border.all(
                color: UiDropdownList.edge,
                width: UiDropdownList._frame * px,
              ),
            ),
            child: _fit(
              px,
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (i, v) in widget.values.indexed)
                    UiControl(
                      autofocus: i == widget.index,
                      pressSound: _off(i) ? UiSound.locked : UiSound.select,
                      onSelected: widget.onFocus == null
                          ? null
                          : () => widget.onFocus!(i),
                      onPressed: _off(i)
                          ? null
                          : () => _fold(() => widget.onPick(i)),
                      stateBuilder: (context, selected, pressed) =>
                          UiPressedLook(
                            pressed: pressed && !_off(i),
                            child: UiFocusFrame(
                              on: selected,
                              locked: _off(i),
                              child: Container(
                                width: (w - 14) * px,
                                height: UiDropdownList.rowHeight * px,
                                padding: EdgeInsets.only(
                                  left: UiDropdownList._textPadding * px,
                                ),
                                alignment: Alignment.centerLeft,
                                child: UiLift(
                                  child: UiText(
                                    v,
                                    style: UiStyles.rowLabel.copyWith(
                                      glyphScale: 0.85,
                                      color: _off(i)
                                          ? const Color(0xFF666666)
                                          : i == widget.index || selected
                                          ? _bright
                                          : const Color(0xFFAAAAAA),
                                    ),
                                    align: UiAlign.left,
                                    width: w - 50,
                                    maxLines: 1,
                                  ),
                                ),
                              ),
                            ),
                          ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _fit(double px, Widget values) {
    final room = widget.maxHeight;
    final inside = room == null
        ? null
        : room - 2 * (UiDropdownList._frame + UiDropdownList._padding);
    if (inside == null ||
        UiDropdownList.heightOf(widget.values.length) <= room!) {
      return values;
    }
    return _scrolled(values, inside, px);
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
    left: UiSettingsLayout.crumbLeft,
    top: UiSettingsLayout.crumbTop,
    child: UiBreadcrumb(
      path,
      onBack: () {
        UiTheme.of(context).sounds.play(UiSound.back);
        onBack();
      },
    ),
  );
}
