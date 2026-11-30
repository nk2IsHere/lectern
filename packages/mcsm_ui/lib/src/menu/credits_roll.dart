// A season's credits as a roll that scrolls up by itself, as the game's
// closing credits scene scrolls its text agent [SRC Credits.lua, Scroll],
// with the episode picked at its top as the season's credits menu picks it
// [SRC Menu_Credits.lua].
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/widgets.dart';

import '../theme/ui_focus.dart';
import '../theme/ui_sounds.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';
import 'strip_arrow.dart' show UiPixelChevron;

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

/// The credits of [episodes], [initial] shown first. Up and down and the
/// wheel move the roll and stop it for a while. Left and right pick the
/// episode.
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
  final _scroll = ScrollController();
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;

  /// The roll moves again once this much time has passed without input.
  Duration _holdUntil = const Duration(seconds: 2);

  /// The roll's speed in reference pixels per second.
  static const _speed = 48.0;
  static const _width = 1400.0;
  static const _pickerHeight = 64.0;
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
    if (now < _holdUntil || !_scroll.hasClients) return;
    final p = _scroll.position;
    if (p.pixels >= p.maxScrollExtent) return;
    final step = _speed * UiScale.of(context) * dt.inMicroseconds / 1e6;
    p.jumpTo(math.min(p.maxScrollExtent, p.pixels + step));
  }

  /// Keeps the roll still for a few seconds after an input moved it.
  void _hold() => _holdUntil = _last + const Duration(seconds: 4);

  void _moveBy(double referencePixels) {
    if (!_scroll.hasClients) return;
    _hold();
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
    setState(() => _episode = n);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _holdUntil = _last + const Duration(seconds: 2);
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
                _hold();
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
                Expanded(
                  child: Listener(
                    onPointerSignal: (s) {
                      if (s is PointerScrollEvent) _hold();
                    },
                    onPointerDown: (_) => _hold(),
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

/// A band darker in its middle third, fading out at its sides, its top and
/// its bottom.
class _Band extends StatelessWidget {
  const _Band();

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (r) => const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Color(0x00000000),
        Color(0xFF000000),
        Color(0xFF000000),
        Color(0x00000000),
      ],
      stops: [0, 0.15, 0.85, 1],
    ).createShader(r),
    child: const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Color(0x00000000),
            Color(0x99000000),
            Color(0x99000000),
            Color(0x00000000),
          ],
          stops: [0.1, 0.32, 0.68, 0.9],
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
      _Arrow(-1, enabled: canBack, onPressed: () => onStep(-1)),
      SizedBox(
        width: 560 * UiScale.of(context),
        child: UiText(label, style: _style, width: 560),
      ),
      _Arrow(1, enabled: canNext, onPressed: () => onStep(1)),
    ],
  );
}

/// An arrow of the picker, the episode strip's pixel chevron, bright under
/// the pointer, nudged while pressed and dim with nothing further.
class _Arrow extends StatefulWidget {
  const _Arrow(this.side, {required this.enabled, required this.onPressed});

  final int side;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  State<_Arrow> createState() => _ArrowState();
}

class _ArrowState extends State<_Arrow> {
  bool _hover = false, _down = false;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return MouseRegion(
      cursor: widget.enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() {
        _hover = false;
        _down = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.enabled ? widget.onPressed : null,
        child: SizedBox(
          width: 64 * px,
          height: 64 * px,
          child: Center(
            child: UiPixelChevron(
              side: widget.side,
              block: 5,
              nudge: _down ? 3 : 0,
              alpha: !widget.enabled
                  ? 0.25
                  : _hover
                  ? 1
                  : 0.8,
            ),
          ),
        ),
      ),
    );
  }
}
