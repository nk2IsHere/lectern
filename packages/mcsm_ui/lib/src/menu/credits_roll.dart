// A season's credits as a roll that scrolls up by itself, as the game's
// closing credits scene scrolls its text agent [SRC Credits.lua, Scroll],
// with the episode picked at its top as the season's credits menu picks it
// [SRC Menu_Credits.lua].
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/widgets.dart';

import '../theme/ui_focus.dart';
import '../theme/ui_scroll.dart';
import '../theme/ui_skin.dart' show UiFocusFrame;
import '../theme/ui_sounds.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';
import '../widgets/list_items.dart' show UiPressable;
import 'strip_arrow.dart' show UiArrowButton;

/// One episode's credits: the picker's [label], the [title] and the roll's
/// [blocks] in the game's text markup, each block after [gaps] empty lines.
/// An empty [title] draws nothing.
/// [style] draws the blocks and [titleStyle] the title.
@immutable
class UiCredits {
  const UiCredits({
    required this.label,
    required this.title,
    required this.blocks,
    required this.gaps,
    required this.style,
    required this.titleStyle,
  });

  final String label;
  final String title;
  final List<String> blocks;
  final List<int> gaps;
  final UiTextStyle style, titleStyle;
}

/// The credits of [episodes], [initial] shown first. The roll scrolls up
/// by itself until the wheel, a drag or the up and down keys move it, which
/// stops it until Enter or its toggle under the picker starts it again.
/// Left and right pick the episode, whose roll starts by itself.
class UiCreditsRoll extends StatefulWidget {
  const UiCreditsRoll(this.episodes, {super.key, required this.initial});

  final List<UiCredits> episodes;
  final int initial;

  @override
  State<UiCreditsRoll> createState() => _UiCreditsRollState();
}

class _UiCreditsRollState extends State<UiCreditsRoll>
    with SingleTickerProviderStateMixin {
  late int _episode = widget.initial;
  late final _scroll = UiScrollController(step: () => 3 * _line);
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;

  /// The roll scrolls by itself, from [_startAt] on.
  bool _auto = true;
  Duration _startAt = const Duration(seconds: 2);

  /// A line of the shown episode's text in logical pixels.
  double _line = 30;

  /// The roll's speed in reference pixels per second.
  static const _speed = 48.0;
  static const _width = 1400.0;
  static const _pickerHeight = 64.0, _toggleHeight = 56.0;
  static const _fade = 72.0;

  @override
  void initState() {
    super.initState();
    if (UiMotion.enabled) _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _tick(Duration now) {
    final dt = now - _last;
    _last = now;
    if (!_auto || now < _startAt || !_scroll.hasClients) return;
    final p = _scroll.position;
    if (p.pixels >= p.maxScrollExtent) {
      // The roll's end stops it. Its toggle starts it again from the top.
      setState(() => _auto = false);
      return;
    }
    final step = _speed * UiScale.of(context) * dt.inMicroseconds / 1e6;
    p.jumpTo(math.min(p.maxScrollExtent, p.pixels + step));
  }

  /// A move by hand stops the roll at once.
  void _manual() {
    if (_auto) setState(() => _auto = false);
  }

  /// Stops the roll or starts it again, from the top at its end.
  void _toggle() {
    UiTheme.of(context).sounds.play(UiSound.press);
    if (_auto) return setState(() => _auto = false);
    if (_scroll.hasClients &&
        _scroll.position.pixels >= _scroll.position.maxScrollExtent) {
      _scroll.jumpTo(0);
    }
    setState(() {
      _auto = true;
      _startAt = _last + const Duration(milliseconds: 300);
    });
  }

  void _moveBy(double referencePixels) {
    if (!_scroll.hasClients) return;
    _manual();
    final p = _scroll.position;
    p.animateTo(
      (p.pixels + referencePixels * UiScale.of(context)).clamp(
        0,
        p.maxScrollExtent,
      ),
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOut,
    );
  }

  void _pick(int step) {
    final n = (_episode + step).clamp(0, widget.episodes.length - 1);
    if (n == _episode) return;
    UiTheme.of(context).sounds.play(UiSound.select);
    setState(() {
      _episode = n;
      _auto = true;
      _startAt = _last + const Duration(seconds: 2);
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final e = widget.episodes[_episode];
    final assets = UiTheme.of(context).assets;
    final line =
        (assets.font(e.style.font)?.font.height ?? 30) *
        e.style.glyphScale *
        e.style.leading;
    _line = line * px;
    return Actions(
      actions: {
        DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
          onInvoke: (i) {
            switch (i.direction) {
              case TraversalDirection.up:
                _moveBy(-3 * line);
              case TraversalDirection.down:
                _moveBy(3 * line);
              case TraversalDirection.left || TraversalDirection.right:
                break;
            }
            return null;
          },
        ),
        UiAdjustIntent: CallbackAction<UiAdjustIntent>(
          onInvoke: (i) {
            _pick(i.step);
            return null;
          },
        ),
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _toggle();
            return null;
          },
        ),
        ScrollIntent: CallbackAction<ScrollIntent>(
          onInvoke: (i) {
            final page =
                (_scroll.hasClients
                    ? _scroll.position.viewportDimension / px
                    : 600) *
                0.8;
            _moveBy(i.direction == AxisDirection.up ? -page : page);
            return null;
          },
        ),
        ScrollToDocumentBoundaryIntent:
            CallbackAction<ScrollToDocumentBoundaryIntent>(
              onInvoke: (i) {
                if (!_scroll.hasClients) return null;
                _manual();
                final p = _scroll.position;
                p.jumpTo(i.forward ? p.maxScrollExtent : 0);
                return null;
              },
            ),
      },
      child: Focus(
        debugLabel: 'credits roll',
        autofocus: true,
        child: Stack(
          children: [
            // A shade from transparent at the sides to dark under the roll's
            // column keeps its text clear over the key art.
            const Positioned.fill(child: IgnorePointer(child: _Band())),
            Column(
              children: [
                SizedBox(
                  height: _pickerHeight * px,
                  child: _Picker(
                    label: e.label,
                    canBack: _episode > 0,
                    canNext: _episode < widget.episodes.length - 1,
                    onStep: _pick,
                  ),
                ),
                SizedBox(
                  height: _toggleHeight * px,
                  child: Center(
                    child: _AutoToggle(auto: _auto, onPressed: _toggle),
                  ),
                ),
                Expanded(
                  child: Listener(
                    onPointerSignal: (s) {
                      if (s is PointerScrollEvent) _manual();
                    },
                    onPointerPanZoomStart: (_) => _manual(),
                    onPointerDown: (_) => _manual(),
                    child: ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (r) => LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: const [
                          Color(0x00000000),
                          Color(0xFF000000),
                          Color(0xFF000000),
                          Color(0x00000000),
                        ],
                        stops: [
                          0,
                          math.min(0.5, _fade * px / r.height),
                          math.max(0.5, 1 - _fade * px / r.height),
                          1,
                        ],
                      ).createShader(r),
                      child: LayoutBuilder(
                        builder: (context, c) => ListView(
                          key: ValueKey(_episode),
                          controller: _scroll,
                          padding: EdgeInsets.only(
                            top: _fade * px,
                            bottom: c.maxHeight / 2,
                          ),
                          children: [
                            if (e.title.isNotEmpty)
                              Center(
                                child: UiText(
                                  e.title,
                                  style: e.titleStyle,
                                  width: _width,
                                ),
                              ),
                            for (final (i, b) in e.blocks.indexed) ...[
                              SizedBox(height: e.gaps[i] * line * px),
                              Center(
                                child: UiText(b, style: e.style, width: _width),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A band darker in its middle, fading out to its sides, its top and its
/// bottom along the menus' smooth falloff.
class _Band extends StatelessWidget {
  const _Band();

  static final _across = UiShade.colors(const Color(0x99000000), hold: 0.4);
  static final _acrossStops = UiShade.stops(hold: 0.4);
  static final _down = UiShade.colors(const Color(0xFF000000), hold: 0.7);
  static final _downStops = UiShade.stops(hold: 0.7);

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (r) => LinearGradient(
      begin: Alignment.center,
      end: Alignment.topCenter,
      colors: _down,
      stops: _downStops,
      tileMode: TileMode.mirror,
    ).createShader(r),
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.center,
          end: Alignment.centerLeft,
          colors: _across,
          stops: _acrossStops,
          tileMode: TileMode.mirror,
        ),
      ),
    ),
  );
}

/// The episode picker: the episode's label between the arrows that pick
/// the one before and the one after.
class _Picker extends StatelessWidget {
  const _Picker({
    required this.label,
    required this.canBack,
    required this.canNext,
    required this.onStep,
  });

  final String label;
  final bool canBack, canNext;
  final void Function(int step) onStep;

  static const _style = UiTextStyle(
    font: 'GameplayDisplaySmall',
    shadowHeight: 3,
    shadowColor: Color(0xFF000000),
  );

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      UiArrowButton(side: -1, enabled: canBack, onPressed: () => onStep(-1)),
      SizedBox(
        width: 560 * UiScale.of(context),
        child: UiText(label, style: _style, width: 560),
      ),
      UiArrowButton(side: 1, enabled: canNext, onPressed: () => onStep(1)),
    ],
  );
}

/// The roll's toggle. It shows a pause sign and "Auto scroll" while the
/// roll scrolls by itself and a play sign and "Paused" in yellow while it
/// stands.
/// It has the focus look under the mouse and the pressed look while held.
class _AutoToggle extends StatefulWidget {
  const _AutoToggle({required this.auto, required this.onPressed});

  final bool auto;
  final VoidCallback onPressed;

  @override
  State<_AutoToggle> createState() => _AutoToggleState();
}

class _AutoToggleState extends State<_AutoToggle> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    final color = widget.auto ? const Color(0xFFDDDDDD) : UiFocusFrame.frame;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: UiPressable(
        onTap: widget.onPressed,
        child: UiFocusFrame(
          on: _hover,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: UiSpace.medium * px,
              vertical: UiSpace.small * px,
            ),
            child: AnimatedSwitcher(
              duration: UiMotion.of(const Duration(milliseconds: 150)),
              child: Row(
                key: ValueKey(widget.auto),
                mainAxisSize: MainAxisSize.min,
                children: [
                  CustomPaint(
                    size: Size(16 * px, 20 * px),
                    painter: _PlayPause(playing: widget.auto, color: color),
                  ),
                  SizedBox(width: UiSpace.medium * px),
                  UiText(
                    widget.auto ? 'Auto scroll' : 'Paused',
                    style: _Picker._style.copyWith(
                      color: color,
                      glyphScale: 0.75,
                    ),
                    maxLines: 1,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A pause sign of two bars while [playing], else a play triangle, of
/// square pixels with the bitmap text's shadow.
class _PlayPause extends CustomPainter {
  _PlayPause({required this.playing, required this.color});

  final bool playing;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final b = size.width / 4;
    void draw(Offset at, Paint paint) {
      if (playing) {
        canvas
          ..drawRect(Rect.fromLTWH(at.dx, at.dy, b, 5 * b), paint)
          ..drawRect(Rect.fromLTWH(at.dx + 2.5 * b, at.dy, b, 5 * b), paint);
        return;
      }
      // The triangle's columns, each a block narrower in height.
      for (var c = 0; c < 4; c++) {
        canvas.drawRect(
          Rect.fromLTWH(at.dx + c * b, at.dy + c * b / 2, b, (5 - c) * b),
          paint,
        );
      }
    }

    draw(Offset(b / 2, b / 2), Paint()..color = const Color(0x99000000));
    draw(Offset.zero, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_PlayPause old) =>
      old.playing != playing || old.color != color;
}
