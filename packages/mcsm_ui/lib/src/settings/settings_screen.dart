// The settings screen: a breadcrumb with the way back at the top left, the
// tabs under it, the shown tab's rows as a list down the left with each
// row's label and value. A panel at the right shows the focused row's
// example and description, as docs/superpowers/specs' menus' layout design
// lays it out after Control's options. The surfaces are S2's: its stone
// button, its selection's blue fill and yellow frame, its fonts and sounds.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../theme/ui_focus.dart';
import '../theme/ui_scroll.dart';
import '../theme/ui_sounds.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';
import 'settings_bars.dart';
import 'settings_controls.dart' show UiMetrics;
import 'settings_data.dart';
import 'settings_rows.dart';

/// The places of the settings screen in reference pixels from the view's
/// top left.
abstract final class UiSettingsLayout {
  static const left = UiSpace.margin;
  static const crumbTop = 52.0;
  // The back icon's and the tab arrow's art start a few texels into their
  // boxes. Their circles sit on the margin with the list's frame.
  static const crumbLeft = UiSpace.margin - 6;
  static const tabsLeft = UiSpace.margin - 4,
      tabsTop = 128.0,
      tabsHeight = 60.0;
  static const listTop = 236.0, listBottom = 1000.0, listWidth = 864.0;
  static const rowHeight = 64.0, rowPitch = 72.0;
  static const labelLeft = 24.0, labelWidth = 370.0;

  /// Every row's value control fills the value column, which ends at the
  /// label's inset from the row's right edge.
  static const valueWidth = UiMetrics.value;
  static const valueLeft = listWidth - labelLeft - valueWidth;
  static const sliderWidth = valueWidth - 100;
  static const scrollbarLeft = left + listWidth + 14, scrollbarWidth = 10.0;
  static const panelLeft = scrollbarLeft + scrollbarWidth + 26;

  /// The list's width in a view [viewWidth] reference pixels wide. The
  /// constants above are the places in a 16:9 view, and a wider view gives
  /// half its extra width to the list and half to the panel.
  static double listWidthIn(double viewWidth) =>
      listWidth + _extra(viewWidth) / 2;
  static double valueLeftIn(double viewWidth) =>
      listWidthIn(viewWidth) - labelLeft - valueWidth;
  static double scrollbarLeftIn(double viewWidth) =>
      scrollbarLeft + _extra(viewWidth) / 2;

  /// The panel's width in a view [viewWidth] wide. It ends on the right
  /// margin.
  static double panelWidthIn(double viewWidth) =>
      viewWidth - UiSpace.margin - panelLeft - _extra(viewWidth) / 2;
  static double _extra(double viewWidth) =>
      math.max(0, viewWidth - uiReferenceWidth);

  /// The row [i]'s box when the list is scrolled [scroll] reference
  /// pixels.
  static Rect rowRect(int i, double scroll) => Rect.fromLTWH(
    left,
    listTop + i * rowPitch - scroll,
    listWidth,
    rowHeight,
  );
}

/// The settings screen of [page]. The keys move the focus over the rows,
/// left and right change the focused row's value, Q and E (a pad's
/// shoulder buttons) switch tabs and Escape goes back.
class UiSettingsScreen extends StatefulWidget {
  const UiSettingsScreen(this.page, {super.key});

  final UiSettingsPage page;

  @override
  State<UiSettingsScreen> createState() => _UiSettingsScreenState();
}

class _UiSettingsScreenState extends State<UiSettingsScreen> {
  /// A controller per tab: a switch shows the old tab's list beside the
  /// new one while it fades.
  final _scrolls = <String, ScrollController>{};
  ScrollController get _scroll => _scrolls.putIfAbsent(
    _tab?.id ?? '',
    () => UiScrollController(
      step: () => UiSettingsLayout.rowPitch * UiScale.of(context),
    ),
  );
  String? _focus;
  String? _open;

  /// The focused slot of each binding row, the slot that waits for its new
  /// input, the panel's note of the last binding and the row it moved.
  final _slots = <String, int>{};
  ({String row, int slot})? _capture;
  ({String row, UiBindResult result})? _note;
  String? _flash;
  Timer? _captureEnd, _flashEnd;

  /// Bumped when a list's size changes, for the scrollbar and the fades.
  final _metrics = ValueNotifier(0);
  int _lastTab = 0;
  int _direction = 1;
  final _links = <String, LayerLink>{};

  /// The rows' focus nodes by tab and row. A tab switch gives the new tab's
  /// row the focus itself: the old tab's row still has it while it fades,
  /// and a focused scope takes no autofocus.
  final _nodes = <String, FocusNode>{};

  FocusNode _node(String row) =>
      _nodes.putIfAbsent('${_tab?.id}/$row', () => FocusNode(debugLabel: row));

  /// The focus of a tab without enabled rows, which keeps the keys on the
  /// screen.
  final _empty = FocusNode(debugLabel: 'no rows', skipTraversal: true);

  void _focusLater() {
    if (widget.page.external) return;
    final f = _focus;
    final node = f == null || !(_tab?.rows.any((r) => r.enabled) ?? false)
        ? _empty
        : _node(f);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && node.context != null) node.requestFocus();
    });
  }

  UiSettingsTab? get _tab => widget.page.shown;

  /// The reference pixels that the left shade reaches past the scrollbar,
  /// under the panel.
  static const _shadeTail = 420.0;

  @override
  void initState() {
    super.initState();
    _lastTab = widget.page.tab;
    _focus = _initialFocus();
  }

  @override
  void didUpdateWidget(UiSettingsScreen old) {
    super.didUpdateWidget(old);
    if (widget.page.external && widget.page.focus != _focus) {
      _focus = widget.page.focus;
      final i = _tab?.rows.indexWhere((r) => r.id == _focus) ?? -1;
      if (i >= 0) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _reveal(i, UiScale.of(context)),
        );
      }
    }
    if (widget.page.tab != _lastTab ||
        (widget.page.external && old.page.shown?.id != widget.page.shown?.id)) {
      _direction = widget.page.tab > _lastTab ? 1 : -1;
      _lastTab = widget.page.tab;
      _focus = _initialFocus();
      _open = null;
      _focusLater();
    }
  }

  @override
  void dispose() {
    _captureEnd?.cancel();
    _flashEnd?.cancel();
    if (_capture != null) UiPadNavigator.capture = null;
    for (final c in _scrolls.values) {
      c.dispose();
    }
    _metrics.dispose();
    _empty.dispose();
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  String? _initialFocus() {
    final rows = _tab?.rows ?? const <UiSetting>[];
    final f = widget.page.focus;
    if (widget.page.external) return f;
    if (f != null && rows.any((r) => r.id == f)) return f;
    return rows.where((r) => r.enabled).firstOrNull?.id ?? rows.firstOrNull?.id;
  }

  void _step(int step) {
    final n = widget.page.tabs.length;
    if (n < 2) return;
    final to = (widget.page.tab + step) % n;
    UiTheme.of(context).sounds.play(UiSound.select);
    widget.page.onTab(to < 0 ? to + n : to);
  }

  UiSettingBinding? _binding(String id) =>
      switch (_tab?.rows.where((r) => r.id == id).firstOrNull) {
        final UiSettingBinding b => b,
        _ => null,
      };

  /// Waits for the new input of [row]'s [slot], the next key or mouse
  /// button or a pad's button for a pad row. Escape and a few seconds
  /// without input cancel.
  void _startCapture(String row, int slot) {
    final b = _binding(row);
    if (b == null || !b.enabled) return;
    setState(() {
      _slots[row] = slot;
      _capture = (row: row, slot: slot);
      _note = null;
    });
    UiPadNavigator.capture = (code) =>
        b.pad ? _bind(UiInput.pad(code)) : _cancelCapture();
    _captureEnd?.cancel();
    _captureEnd = Timer(const Duration(seconds: 8), _cancelCapture);
  }

  void _endCapture() {
    _captureEnd?.cancel();
    UiPadNavigator.capture = null;
  }

  void _cancelCapture() {
    if (_capture == null || !mounted) return;
    _endCapture();
    UiTheme.of(context).sounds.play(UiSound.back);
    setState(() => _capture = null);
  }

  /// Binds [input] to the slot that waits, or clears the focused slot of
  /// the focused row for a null [input].
  void _bind(UiInput? input) {
    final at =
        _capture ??
        (_focus == null ? null : (row: _focus!, slot: _slots[_focus] ?? 0));
    if (at == null || !mounted) return;
    final b = _binding(at.row);
    _endCapture();
    if (b == null) return setState(() => _capture = null);
    _answer(at.row, b.onBind(at.slot, input));
  }

  /// Gives the action of binding row [id] its default inputs again.
  void _reset(String id) {
    final b = _binding(id);
    if (b == null || !b.changed || !mounted) return;
    _endCapture();
    _answer(id, b.onReset!());
  }

  /// Shows [r], the answer to a change of [row]'s inputs, in the panel and
  /// lights the row whose binding it moved.
  void _answer(String row, UiBindResult? r) {
    UiTheme.of(
      context,
    ).sounds.play(r == null || r.refused ? UiSound.locked : UiSound.press);
    setState(() {
      _capture = null;
      _note = r == null ? null : (row: row, result: r);
      _flash = r?.moved;
    });
    _flashEnd?.cancel();
    if (r?.moved != null) {
      _flashEnd = Timer(const Duration(milliseconds: 900), () {
        if (mounted) setState(() => _flash = null);
      });
    }
  }

  /// Takes the keys while a slot waits. Escape cancels and any other key is
  /// the new input. Delete clears the focused slot of a binding row and R
  /// gives its action its default inputs again.
  KeyEventResult _captureKey(FocusNode _, KeyEvent e) {
    if (_capture case final c?) {
      if (e is! KeyDownEvent) return KeyEventResult.handled;
      if (e.logicalKey == LogicalKeyboardKey.escape) {
        _cancelCapture();
      } else if (_binding(c.row)?.pad ?? false) {
        UiTheme.of(context).sounds.play(UiSound.locked);
      } else {
        _bind(UiInput.key(e.logicalKey.keyId));
      }
      return KeyEventResult.handled;
    }
    if (e is KeyDownEvent &&
        e.logicalKey == LogicalKeyboardKey.keyR &&
        _focus != null &&
        (_binding(_focus!)?.changed ?? false)) {
      _reset(_focus!);
      return KeyEventResult.handled;
    }
    if (e is KeyDownEvent &&
        e.logicalKey == LogicalKeyboardKey.delete &&
        _focus != null &&
        _binding(_focus!) != null) {
      _bind(null);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _back() {
    if (_capture != null) return _cancelCapture();
    if (_open != null) {
      setState(() => _open = null);
      return;
    }
    widget.page.onBack();
  }

  /// Scrolls row [i] into the list's room.
  void _reveal(int i, double px) {
    final p = _scroll.positions.lastOrNull;
    if (p == null) return;
    final room = p.viewportDimension;
    // A row past the first or the last keeps a row's room to the list's
    // edge, which fades while rows are hidden past it.
    final rows = _tab?.rows.length ?? 0;
    final pitch = UiSettingsLayout.rowPitch * px;
    final top = i * pitch - (i > 0 ? pitch : 0);
    final bottom = (i + 1) * pitch + (i < rows - 1 ? pitch : 0);
    final at = p.pixels;
    final to = top < at
        ? top
        : bottom > at + room
        ? bottom - room
        : at;
    if (to == at) return;
    p.animateTo(
      to.clamp(0, p.maxScrollExtent),
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final page = widget.page;
    final tab = _tab;
    final rows = tab?.rows ?? const <UiSetting>[];
    final focused = rows
        .where((r) => r.id == _focus && r is! UiSettingHeading)
        .firstOrNull;
    const l = UiSettingsLayout.left;
    final capture = _capture;
    return UiInputScope(
      onBack: _back,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _captureKey,
        child: Actions(
          actions: {
            UiTabIntent: CallbackAction<UiTabIntent>(
              onInvoke: (i) {
                _step(i.step);
                return null;
              },
            ),
          },
          child: Stack(
            children: [
              // A shade under the breadcrumb, the tabs and the list keeps
              // their text readable over a bright backdrop. It fades out
              // towards the panel.
              if (!page.external)
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width:
                      (UiSettingsLayout.scrollbarLeftIn(
                            UiScale.widthOf(context),
                          ) +
                          _shadeTail) *
                      px,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: UiShade.colors(
                            const Color(0xC0000000),
                            hold: 0.45,
                          ),
                          stops: UiShade.stops(hold: 0.45),
                        ),
                      ),
                    ),
                  ),
                ),
              // A tab without rows keeps the keys on the screen. A child that
              // is not positioned would size the stack to itself, and the
              // stack clips the page to that size under loose constraints.
              if (!page.external &&
                  tab?.body == null &&
                  !rows.any((r) => r.enabled))
                Positioned(
                  left: 0,
                  top: 0,
                  child: Focus(
                    focusNode: _empty,
                    autofocus: true,
                    child: const SizedBox.shrink(),
                  ),
                ),
              UiAt(
                left: UiSettingsLayout.crumbLeft,
                top: UiSettingsLayout.crumbTop,
                child: UiBreadcrumb(
                  page.path,
                  external: page.external,
                  onBack: () {
                    UiTheme.of(context).sounds.play(UiSound.back);
                    page.onBack();
                  },
                ),
              ),
              UiAt(
                left: UiSettingsLayout.tabsLeft,
                top: UiSettingsLayout.tabsTop,
                child: UiTabBar(
                  labels: [for (final t in page.tabs) t.label],
                  index: page.tab,
                  padGlyphs: page.padGlyphs,
                  onTab: (i) {
                    if (i == page.tab) return;
                    UiTheme.of(context).sounds.play(UiSound.select);
                    page.onTab(i);
                  },
                  onStep: _step,
                ),
              ),
              // A tab's body spans the list and the panel.
              Positioned(
                left: l * px,
                top: UiSettingsLayout.listTop * px,
                width: tab?.body == null
                    ? UiSettingsLayout.listWidthIn(UiScale.widthOf(context)) *
                          px
                    : (UiScale.widthOf(context) - 2 * l) * px,
                height:
                    (UiSettingsLayout.listBottom - UiSettingsLayout.listTop) *
                    px,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.topLeft,
                    children: [...previous, ?current],
                  ),
                  transitionBuilder: (child, a) {
                    final current = child.key == ValueKey(tab?.id);
                    if (page.external) {
                      return FadeTransition(opacity: a, child: child);
                    }
                    final slide =
                        Tween(
                          begin: Offset(0.04 * _direction, 0),
                          end: Offset.zero,
                        ).animate(
                          CurvedAnimation(parent: a, curve: Curves.easeOut),
                        );
                    // The tab going out keeps its place in the tree, which
                    // keeps its state while it fades.
                    return IgnorePointer(
                      ignoring: !current,
                      child: ExcludeFocus(
                        excluding: !current,
                        child: FadeTransition(
                          opacity: a,
                          child: SlideTransition(
                            position: current
                                ? slide
                                : const AlwaysStoppedAnimation(Offset.zero),
                            child: child,
                          ),
                        ),
                      ),
                    );
                  },
                  child: KeyedSubtree(
                    key: ValueKey(tab?.id),
                    child: tab?.body?.call(context) ?? _list(rows, px),
                  ),
                ),
              ),
              if (tab?.body == null)
                Positioned(
                  left:
                      UiSettingsLayout.scrollbarLeftIn(
                        UiScale.widthOf(context),
                      ) *
                      px,
                  top: UiSettingsLayout.listTop * px,
                  width: UiSettingsLayout.scrollbarWidth * px,
                  height:
                      (UiSettingsLayout.listBottom - UiSettingsLayout.listTop) *
                      px,
                  child: UiScrollbar(_scroll, metrics: _metrics),
                ),
              // A page of the game's without rows, such as its controls
              // diagram, keeps the room for its own picture. The panel keeps
              // its right margin in a view wider than 16:9.
              if (tab?.body == null && (!page.external || rows.isNotEmpty))
                Positioned(
                  right: UiSpace.margin * px,
                  top: UiSettingsLayout.listTop * px,
                  width:
                      UiSettingsLayout.panelWidthIn(UiScale.widthOf(context)) *
                      px,
                  height:
                      (UiSettingsLayout.listBottom - UiSettingsLayout.listTop) *
                      px,
                  child: ExcludeFocus(
                    child: UiSettingPanel(
                      focused,
                      key: const ValueKey('panel'),
                      capturing: capture != null && capture.row == focused?.id,
                      note: _note?.row == focused?.id ? _note?.result : null,
                    ),
                  ),
                ),
              if (rows.where((r) => r.id == _open).firstOrNull
                  case final UiSettingChoice c?)
                ..._dropdown(c, px),
              // A slot that waits takes the next mouse button, which a pad
              // row answers by cancelling.
              if (capture != null)
                Positioned.fill(
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (e) => (_binding(capture.row)?.pad ?? true)
                        ? _cancelCapture()
                        : _bind(UiInput.mouse(e.buttons & -e.buttons)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _list(List<UiSetting> rows, double px) {
    // A tab's list keeps its own controller while it fades out beside the
    // next tab's.
    final scroll = _scroll;
    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: ListenableBuilder(
        listenable: Listenable.merge([scroll, _metrics]),
        builder: (context, child) {
          final p = scroll.positions.lastOrNull;
          final sized = p != null && p.hasContentDimensions;
          final below = sized && p.pixels < p.maxScrollExtent - 1;
          final above = sized && p.pixels > 1;
          // The list fades out at its last visible rows while rows are
          // hidden past them. It fades at its first rows while rows are
          // hidden above.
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
              stops: [0, above ? 0.08 : 0, below ? 0.88 : 1, 1],
            ).createShader(r),
            child: child,
          );
        },
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (_) {
            _metrics.value++;
            return false;
          },
          child: SingleChildScrollView(
            controller: scroll,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, r) in rows.indexed)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom:
                          (UiSettingsLayout.rowPitch -
                              UiSettingsLayout.rowHeight) *
                          px,
                    ),
                    child: FocusTraversalOrder(
                      order: NumericFocusOrder(i.toDouble()),
                      child: _flashed(
                        r.id == _flash,
                        px,
                        UiSettingRow(
                          r,
                          external: widget.page.external,
                          selected: widget.page.external && r.id == _focus,
                          key: ValueKey('${_tab?.id}/${r.id}'),
                          autofocus: r.id == _focus,
                          focusNode: widget.page.external ? null : _node(r.id),
                          link: _links.putIfAbsent(r.id, LayerLink.new),
                          open: _open == r.id,
                          onSelected: () {
                            // A row the pointer moved to is in view. A scroll
                            // there would move the list under it.
                            if (!UiControl.focusedByPointer) _reveal(i, px);
                            if (_focus != r.id) setState(() => _focus = r.id);
                          },
                          onOpen: () => setState(() => _open = r.id),
                          slot: _slots[r.id] ?? 0,
                          capturing: _capture?.row == r.id
                              ? _capture!.slot
                              : -1,
                          onSlot: (i) => setState(() => _slots[r.id] = i),
                          onCapture: (i) => _startCapture(r.id, i),
                          onReset: () => _reset(r.id),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// [row] under a yellow light that fades while [on], the answer of a
  /// row whose binding another row's new input moved.
  Widget _flashed(bool on, double px, Widget row) => Stack(
    children: [
      row,
      Positioned.fill(
        child: IgnorePointer(
          child: AnimatedOpacity(
            opacity: on ? 1 : 0,
            duration: Duration(milliseconds: on ? 80 : 600),
            child: const ColoredBox(color: Color(0x40FFD866)),
          ),
        ),
      ),
    ],
  );

  List<Widget> _dropdown(UiSettingChoice c, double px) => [
    Positioned.fill(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _open = null),
      ),
    ),
    Positioned(
      left: 0,
      top: 0,
      child: CompositedTransformFollower(
        link: _links[c.id]!,
        targetAnchor: Alignment.bottomLeft,
        // The field's stone is a few texels inside its box on every side.
        // The list starts at the stone's bottom edge and takes its width.
        offset: Offset(UiDropdownList.inset * px, -UiDropdownList.inset * px),
        child: UiDropdownList(
          width: UiMetrics.value - 2 * UiDropdownList.inset,
          values: c.values,
          index: c.index,
          onPick: (i) {
            setState(() => _open = null);
            if (i != c.index) c.onChanged(i);
          },
          onClose: () => setState(() => _open = null),
        ),
      ),
    ),
  ];
}

/// The panel beside the list for the focused [setting]: its label, its
/// example, its description and the reason a disabled row takes no
/// change. A new setting's content fades in.
class UiSettingPanel extends StatelessWidget {
  const UiSettingPanel(
    this.setting, {
    super.key,
    this.capturing = false,
    this.note,
  });

  final UiSetting? setting;

  /// The setting waits for its new input.
  final bool capturing;

  /// The answer to the setting's last new input.
  final UiBindResult? note;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final s = setting;
    const pad = 36.0;
    final w = UiSettingsLayout.panelWidthIn(UiScale.widthOf(context));
    return UiPanelBox(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 140),
        child: s == null
            ? const SizedBox.expand()
            : Padding(
                key: ValueKey(s.id),
                padding: EdgeInsets.all(pad * px),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    UiText(
                      s.label,
                      style: const UiTextStyle(
                        font: 'GameplayDisplayMedium',
                        shadowHeight: 4,
                        shadowColor: Color(0xFF000000),
                      ),
                      align: UiAlign.left,
                      width: w - 2 * pad,
                      maxLines: 2,
                    ),
                    SizedBox(height: 20 * px),
                    if (s.example case final e?) ...[
                      SizedBox(
                        width: (w - 2 * pad) * px,
                        height: math.min(380, (w - 2 * pad) * 9 / 16) * px,
                        child: UiInsetBox(child: Builder(builder: e)),
                      ),
                      SizedBox(height: 24 * px),
                    ],
                    if (s.description.isNotEmpty)
                      Flexible(
                        child: _PanelText(s.description, width: w - 2 * pad),
                      ),
                    if (s is UiSettingBinding) ...[
                      SizedBox(height: 16 * px),
                      UiText(
                        capturing
                            ? s.pad
                                  ? 'Press the new button on the pad. '
                                        'Escape cancels.'
                                  : 'Press the new key or mouse button. '
                                        'Escape cancels.'
                            : note?.note ??
                                  (s.pad
                                      ? 'Press A or click a slot, then the '
                                            'new button.'
                                      : 'Press Enter or click a slot, then '
                                            'the new key or mouse button. '
                                            'Delete clears a slot.'),
                        style: _description.copyWith(
                          color: capturing || note != null
                              ? const Color(0xFFFFD866)
                              : const Color(0xFFAAAAAA),
                        ),
                        align: UiAlign.left,
                        width: w - 2 * pad,
                      ),
                    ],
                    if (s.disabled case final why?) ...[
                      SizedBox(height: 16 * px),
                      UiText(
                        why,
                        style: _description.copyWith(
                          color: const Color(0xFFFFD866),
                        ),
                        align: UiAlign.left,
                        width: w - 2 * pad,
                      ),
                    ],
                  ],
                ),
              ),
      ),
    );
  }

  static const _description = UiTextStyle(
    font: 'GameplayBodySmall',
    color: Color(0xFFDDDDDD),
    shadowHeight: 2,
    shadowColor: Color(0xFF000000),
  );
}

/// A description that scrolls with the wheel where it is longer
/// than the panel, such as a licence.
class _PanelText extends StatefulWidget {
  const _PanelText(this.text, {required this.width});

  final String text;
  final double width;

  @override
  State<_PanelText> createState() => _PanelTextState();
}

class _PanelTextState extends State<_PanelText> {
  late final _scroll = UiScrollController(
    step: () => 3 * 30 * UiScale.of(context),
  );

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return Stack(
      children: [
        SingleChildScrollView(
          controller: _scroll,
          child: UiText(
            widget.text,
            style: UiSettingPanel._description,
            align: UiAlign.left,
            width: widget.width - 24,
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: UiSettingsLayout.scrollbarWidth * px,
          child: UiScrollbar(_scroll),
        ),
      ],
    );
  }
}
