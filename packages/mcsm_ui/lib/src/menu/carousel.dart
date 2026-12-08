// S2's episode select, a carousel of cards along the bottom over the
// selected card's key art, with its title, status, description and action
// button at the left [SRC ui_carouselDisplay.scene, Menu_Carousel.lua,
// UI_CarouselElementEpisode.lua] [ORACLE S2 episode select at 1280x800,
// Episode 1 and Episode 5 selected].
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../settings/settings_bars.dart' show UiBackBar;
import '../theme/ui_focus.dart';
import '../theme/ui_scroll.dart';
import '../theme/ui_skin.dart';
import '../theme/ui_sounds.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';
import '../widgets/legend_popup.dart';
import 'carousel_note.dart';
import 'list_menu.dart';
import 'strip_arrow.dart';

/// One card of a carousel. [label] is under the card, [image] its picture
/// and [tag] the small text over its top left. [title] is the game's
/// markup of the heading and title, [status] the line under it and
/// [action] the button under the description.
@immutable
class UiCarouselCard {
  const UiCarouselCard({
    required this.id,
    required this.label,
    this.image,
    this.tag = '',
    this.backdrop,
    this.title = '',
    this.status = '',
    this.body = '',
    this.action,
    this.note = '',
    this.noteWarns = true,
    this.legend = const [],
  });

  final String id, label, tag, title, status, body;

  /// The lines in place of the action button of a card without [action],
  /// such as why its episode does not start and the way to fix it. Such a
  /// card shows its picture in grey.
  final String note;

  /// The [note] is a warning, such as an episode converted on another
  /// computer. Without it the note states a passing state, such as an
  /// episode that waits for its conversion.
  final bool noteWarns;

  /// The card has [note] in place of an action.
  bool get unavailable => action == null && note.isNotEmpty;
  final String? image, backdrop;
  final UiMenuButton? action;

  /// The legend entries of this card after the page's own, such as More
  /// Options.
  final List<UiLegendEntry> legend;
}

/// A carousel page with its [cards], the card [focus] selected when it
/// opens, the [legend] and [onBack]. [onSelected] reports the selected
/// card.
@immutable
class UiCarouselPage {
  const UiCarouselPage({
    required this.id,
    required this.cards,
    this.focus,
    this.legend = const [],
    this.onBack,
    this.onSelected,
    this.path = const [],
  });

  final String id;

  /// The breadcrumb of the way back at the top left.
  final List<String> path;
  final List<UiCarouselCard> cards;
  final String? focus;
  final List<UiLegendEntry> legend;
  final VoidCallback? onBack;
  final ValueChanged<String>? onSelected;
}

/// The places of the carousel in reference pixels. The exe sizes its UI by
/// the view's height of 10.8 units. Its aspect chore moves the left edge
/// of the texts and the cards to -8 units at 16:9 and -7.2 at 16:10 [SRC
/// Menu_Carousel.lua ui_menu_carouselAspectRatio.chore, AspectRatio.lua]
/// [ORACLE S2 episode select at 1280x800, cards 3 by 1.67 units every 3.25
/// units, description lines 0.39 units apart].
abstract final class UiCarouselLayout {
  static const left = UiSpace.margin;
  static const titleTop = 100.0;
  static const titleBottom = 214.0;
  static const titleWidth = 800.0;
  static const statusTop = 221.0;
  static const bodyTop = 254.0;
  static const bodyWidth = 700.0;

  /// The gap between the texts' last line and the action button, which
  /// follows the texts as the exe's does a four-line description.
  static const actionGap = 24.0;

  /// The action button's box, its selected frame included.
  static const actionSize = Size(503, 92);
  static const cardTop = 711.0;
  static const cardSize = Size(300, 167);
  static const cardPitch = 325.0;
  static const labelTop = 886.0;
  static const legendTop = 960.0;

  /// The number of cards that fit whole between the margins of a view
  /// [viewWidth] wide, at least one.
  static int shownIn(double viewWidth) => math.max(
    1,
    ((viewWidth - 2 * left + cardPitch - cardSize.width) / cardPitch).floor(),
  );

  /// The right end's band in a view [viewWidth] wide starts this far from
  /// the view's right edge, a gap after the last whole card.
  static double rightEndIn(double viewWidth) => math.max(
    left,
    viewWidth -
        left -
        shownIn(viewWidth) * cardPitch +
        cardPitch -
        cardSize.width -
        10,
  );
}

/// The shades with the arrows at the row's ends, their top and height in
/// reference pixels. The left one fills the left margin and the right one
/// the room after the last whole card ([UiCarouselLayout.rightEndIn]).
const _endTop = UiCarouselLayout.cardTop - 60;
const _endHeight =
    UiCarouselLayout.labelTop - UiCarouselLayout.cardTop + 60 + 80;

/// `ui_carouselDisplay_mainButton.d3dmesh`, its four states a quarter of
/// the texture apart, the region of the selected state's frame.
const _mainButton = UiSlice(
  'ui_carouselDisplay_mainButton',
  Rect.fromLTRB(4 / 512, 15 / 512, 509 / 512, 112 / 512),
  border: EdgeInsets.symmetric(horizontal: 14),
  stateStep: Offset(0, 0.25),
);

/// The textures the carousel draws.
const carouselTextures = [
  'ui_carouselDisplay_mainButton',
  'ui_carouselDisplay_backgroundGradient',
  'ui_carouselElement_colorHolder',
  'ui_carouselTab_shoulderButtonMouseLeft',
  'ui_carouselTab_shoulderButtonMouseRight',
  'ui_legend_moreIcon',
  uiWarningGlyph,
];

/// The colour matrix of the picture of a card without an action. It turns
/// the picture grey by the Rec. 709 luma at 55 % of its brightness.
const _greyed = <double>[
  0.117, 0.393, 0.040, 0, 0, //
  0.117, 0.393, 0.040, 0, 0,
  0.117, 0.393, 0.040, 0, 0,
  0, 0, 0, 1, 0,
];

/// The text styles of the carousel, from its agents' text keys.
abstract final class _Styles {
  static const title = UiTextStyle(
    font: 'GameplayDisplayLarge',
    glyphScale: 0.9,
    leading: 0.9,
    shadowHeight: 4,
  );
  static const status = UiTextStyle(
    font: 'GameplayBodySmall',
    glyphScale: 0.9,
    shadowHeight: 2,
  );
  static const body = UiTextStyle(
    font: 'MenuBodySmall',
    glyphScale: 0.95,
    leading: 1.45,
    shadowHeight: 2,
  );
  static const action = UiTextStyle(
    font: 'GameplayDisplaySmall',
    shadowHeight: 4,
    shadowColor: Color(0xCC000000),
  );
  static const label = UiTextStyle(
    font: 'GameplayDisplaySmall',
    glyphScale: 0.9,
    shadowHeight: 3,
    shadowColor: Color(0xFF000000),
  );
  static const tag = UiTextStyle(
    font: 'MenuBodySmall',
    glyphScale: 0.7,
    background: Color(0xB0000000),
    backgroundExtrude: Offset(6, 3),
  );
}

/// S2's episode select over [page]. Left and right move the selection
/// along the cards, up and down between the cards and the action button,
/// which a card's press selects. The mouse over a card shows the focus
/// look on it and a click selects it [owner's note 3: a card selected by
/// the hover alone could not be kept]. The wheel, a trackpad's pan and a
/// drag move the row a card at a time and keep the selection.
class UiCarousel extends StatefulWidget {
  const UiCarousel(this.page, {super.key});

  final UiCarouselPage page;

  @override
  State<UiCarousel> createState() => UiCarouselState();
}

class UiCarouselState extends State<UiCarousel> {
  /// The selected card.
  int index = 0;

  /// How many cards moved off the row to the left.
  int _first = 0;
  double get _scroll => _first * UiCarouselLayout.cardPitch;

  /// The side the selection last moved to, 1 right and -1 left.
  int _moved = 1;

  final _action = FocusNode();
  final _cards = <FocusNode>[];

  /// The selected card's first legend button, such as More Options.
  final _more = FocusNode();

  @override
  void initState() {
    super.initState();
    final i = widget.page.cards.indexWhere((c) => c.id == widget.page.focus);
    index = i < 0 ? 0 : i;
  }

  /// Whether the row has scrolled to the first selection, which needs the
  /// view's width from the context.
  bool _placed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_placed) {
      _placed = true;
      _follow();
    }
  }

  @override
  void dispose() {
    _action.dispose();
    _more.dispose();
    for (final n in _cards) {
      n.dispose();
    }
    super.dispose();
  }

  FocusNode _card(int i) {
    while (_cards.length <= i) {
      _cards.add(FocusNode());
    }
    return _cards[i];
  }

  double _cardLeft(int i) =>
      UiCarouselLayout.left + i * UiCarouselLayout.cardPitch - _scroll;

  /// The cards that fit whole between the margins.
  int get _shown => UiCarouselLayout.shownIn(UiScale.widthOf(context));

  /// Moves the cards a whole card at a time when the selected one is off
  /// the row, as Menu_Carousel.lua's MoveToSelectedElement does. The first
  /// card shown starts on the left margin.
  void _follow() {
    if (index >= _first + _shown) _first = index - _shown + 1;
    if (index < _first) _first = index;
  }

  /// Moves the row [step] cards along, the selection staying where it is.
  void scrollBy(int step) {
    final last = math.max(0, widget.page.cards.length - _shown);
    final f = (_first + step).clamp(0, last);
    if (f != _first) setState(() => _first = f);
  }

  /// Selects card [i], keeping the focus on the action button when the
  /// card has one. A card without one, such as an episode in work, takes
  /// the focus itself. The focus would otherwise go to another card when
  /// the button leaves the tree, and that card would take the selection.
  void select(int i) {
    final cards = widget.page.cards;
    if (cards.isEmpty) return;
    final n = i.clamp(0, cards.length - 1);
    if (n != index) {
      setState(() {
        _moved = n > index ? 1 : -1;
        index = n;
        _follow();
      });
      widget.page.onSelected?.call(cards[n].id);
    }
    if (!_action.hasFocus || cards[n].action == null) _card(n).requestFocus();
  }

  /// The selected card's first legend entry that does something.
  UiLegendEntry? get _cardMore => widget.page.cards[index].legend
      .where((e) => e.onPressed != null)
      .firstOrNull;

  /// The action button of the selected card, as a card's press or up from
  /// the cards selects it.
  void focusAction() {
    if (widget.page.cards[index].action != null) _action.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.page;
    if (page.cards.isEmpty) return const SizedBox.shrink();
    final card = page.cards[index];
    final px = UiScale.of(context);
    return UiInputScope(
      onBack: page.onBack,
      child: Actions(
        actions: {
          DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
            onInvoke: (i) {
              switch (i.direction) {
                case TraversalDirection.up:
                  _more.hasFocus ? _card(index).requestFocus() : focusAction();
                case TraversalDirection.down:
                  _card(index).hasFocus && _cardMore != null
                      ? _more.requestFocus()
                      : _card(index).requestFocus();
                case TraversalDirection.left:
                  select(index - 1);
                case TraversalDirection.right:
                  select(index + 1);
              }
              return null;
            },
          ),
          // A pad's top button opens the selected card's first legend
          // entry, as S2's episode select gives More Options that button
          // [SRC Menu_Episodes.lua Menu_Episodes_UpdateLegend].
          UiRowActionIntent: CallbackAction<UiRowActionIntent>(
            onInvoke: (i) {
              if (i.index != 0) return null;
              if (_cardMore?.onPressed case final press?) {
                UiTheme.of(context).sounds.play(UiSound.back);
                press();
              }
              return null;
            },
          ),
        },
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                // The new art slides in from the side the selection moved
                // to while the old one fades, as S2's transition chore
                // moves its two image agents [SRC Menu_Carousel.lua
                // PopulateElement].
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  switchInCurve: Curves.easeOutCubic,
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position: Tween(
                        begin: Offset(0.04 * _moved, 0),
                        end: Offset.zero,
                      ).animate(a),
                      child: child,
                    ),
                  ),
                  child: SizedBox.expand(
                    key: ValueKey(card.backdrop),
                    child: card.backdrop == null
                        ? const ColoredBox(color: Color(0xFF000000))
                        : _art(card.backdrop!, px),
                  ),
                ),
              ),
            ),
            // ui_carouselDisplay_backgroundGradient, 20.5 by 11.8 units
            // centred, darkens the art's bottom under the cards. A view
            // wider than the texture stretches it to its width.
            Positioned(
              left: (UiScale.widthOf(context) - _gradientWidth) / 2 * px,
              top: (uiReferenceHeight - 1180) / 2 * px,
              width: _gradientWidth * px,
              height: (1180 + _dy) * px,
              // A kit without the shade shows the art unshaded.
              child: const IgnorePointer(
                child: UiImage(
                  'ui_carouselDisplay_backgroundGradient',
                  fallback: Color(0x00000000),
                ),
              ),
            ),
            UiAt(
              left: UiCarouselLayout.left,
              top: UiCarouselLayout.titleTop,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IgnorePointer(child: _texts(card, px)),
                  if (card.action case final a?) ...[
                    SizedBox(height: UiCarouselLayout.actionGap * px),
                    // The button's box holds its selected frame, 4
                    // reference pixels round its stone.
                    Transform.translate(
                      offset: Offset(-4 * px, 0),
                      child: _ActionButton(
                        key: ValueKey('${page.id}/${card.id}/action'),
                        button: a,
                        node: _action,
                        onAdjust: (s) => select(index + s),
                      ),
                    ),
                  ] else if (card.note.isNotEmpty) ...[
                    SizedBox(height: UiCarouselLayout.actionGap * px),
                    UiCarouselNote(
                      card.note,
                      key: ValueKey('${page.id}/${card.id}/note'),
                      width: UiCarouselLayout.titleWidth,
                      warn: card.noteWarns,
                    ),
                  ],
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: (UiCarouselLayout.cardTop + _dy - 8) * px,
              height:
                  (UiCarouselLayout.labelTop - UiCarouselLayout.cardTop + 56) *
                  px,
              // The wheel and a pan move the row a card a step. The row
              // eases to its place.
              child: UiStepScroll(
                axis: Axis.horizontal,
                pitch: () => UiCarouselLayout.cardPitch * UiScale.of(context),
                onStep: scrollBy,
                child: ClipRect(
                  child: _fadedEnds(
                    TweenAnimationBuilder<double>(
                      tween: Tween(end: _scroll),
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      builder: (context, at, _) => _row(page, px, at),
                    ),
                  ),
                ),
              ),
            ),
            // The arrows show while there is more than one card, dim at
            // the row's ends.
            if (page.cards.length > 1)
              for (final side in const [-1, 1])
                _arrow(
                  side,
                  side < 0 ? index > 0 : index < page.cards.length - 1,
                ),
            if (page.onBack case final back?)
              UiBackBar(path: page.path, onBack: back),
            UiAt(
              left: UiCarouselLayout.left,
              top: UiCarouselLayout.legendTop + _dy,
              child: UiLegend(
                [
                  for (final e in [...page.legend, ...card.legend])
                    if (!UiBackBar.isBack(e)) e,
                ],
                focused: _cardMore,
                focusNode: _more,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _texts(UiCarouselCard card, double px) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        height: (UiCarouselLayout.titleBottom - UiCarouselLayout.titleTop) * px,
        child: Align(
          alignment: Alignment.bottomLeft,
          child: UiText(
            card.title,
            style: _Styles.title,
            align: UiAlign.left,
            width: UiCarouselLayout.titleWidth,
            maxLines: 3,
          ),
        ),
      ),
      SizedBox(
        height: (UiCarouselLayout.bodyTop - UiCarouselLayout.titleBottom) * px,
        child: Padding(
          padding: EdgeInsets.only(
            top:
                (UiCarouselLayout.statusTop - UiCarouselLayout.titleBottom) *
                px,
          ),
          child: UiText(
            card.status,
            style: _Styles.status,
            align: UiAlign.left,
            maxLines: 1,
          ),
        ),
      ),
      if (card.body.isNotEmpty)
        UiText(
          card.body,
          style: _Styles.body,
          align: UiAlign.left,
          width: UiCarouselLayout.bodyWidth,
          maxLines: 5,
        ),
    ],
  );

  Widget _row(UiCarouselPage page, double px, double scroll) => Stack(
    clipBehavior: Clip.none,
    children: [
      for (final (i, c) in page.cards.indexed)
        Positioned(
          left: (_cardLeft(i) + _scroll - scroll) * px,
          top: 8 * px,
          width: UiCarouselLayout.cardSize.width * px,
          height:
              (UiCarouselLayout.labelTop - UiCarouselLayout.cardTop + 40) * px,
          child: _Card(
            key: ValueKey('${page.id}/${c.id}'),
            card: c,
            current: i == index,
            node: _card(i),
            autofocus: i == index,
            onSelected: () => select(i),
            onAdjust: (s) => select(index + s),
            onPressed: () {
              select(i);
              focusAction();
            },
          ),
        ),
    ],
  );

  double get _gradientWidth => math.max(2050, UiScale.widthOf(context));

  /// The height that a view narrower than 16:9 has over its 16:9 width's
  /// share, in reference pixels. The texts stay at the top, and the cards,
  /// their arrows and the legend keep their 16:9 distance from the bottom.
  double get _dy => math.max(0, UiScale.heightOf(context) - uiReferenceHeight);

  /// The key art [image] over the view. A view narrower than 16:9 shows it
  /// whole across its width at the top, fading to black over its lower
  /// third. A wider view is covered by it.
  Widget _art(String image, double px) {
    if (_dy <= 0) return UiImage(image, cover: true);
    return ColoredBox(
      color: const Color(0xFF000000),
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: uiReferenceHeight * px,
            child: UiImage(image, key: const ValueKey('carousel-art')),
          ),
          _fade(px, uiReferenceHeight - _artFade, Alignment.bottomCenter),
        ],
      ),
    );
  }

  /// The art's fade into the room under it, in reference pixels.
  static const _artFade = 360.0;

  /// A fade to black from [from], the dark side, over [_artFade] reference
  /// pixels from [top].
  Widget _fade(double px, double top, Alignment from) => Positioned(
    left: 0,
    right: 0,
    top: top * px,
    height: _artFade * px,
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: from,
          end: -from,
          colors: UiShade.colors(const Color(0xFF000000)),
          stops: UiShade.stops(),
        ),
      ),
    ),
  );

  /// [row] faded out past the whole cards on either side, under the arrows'
  /// bands. A card that the view's edge cuts does not show.
  Widget _fadedEnds(Widget row) {
    final w = UiScale.widthOf(context);
    final start = UiCarouselLayout.left - 8;
    final end = w - UiCarouselLayout.rightEndIn(w) - 2;
    const fade = 16.0;
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) => LinearGradient(
        colors: const [
          Color(0x00000000),
          Color(0xFF000000),
          Color(0xFF000000),
          Color(0x00000000),
        ],
        stops: [
          ((start - fade) / w).clamp(0.0, 1.0),
          (start / w).clamp(0.0, 1.0),
          (end / w).clamp(0.0, 1.0),
          ((end + fade) / w).clamp(0.0, 1.0),
        ],
      ).createShader(r),
      child: row,
    );
  }

  /// The row's end on [side], whose arrow moves the selection a card along
  /// while [more] cards are on that side.
  Widget _arrow(int side, bool more) {
    final w = UiScale.widthOf(context);
    final width = side < 0
        ? UiCarouselLayout.left
        : UiCarouselLayout.rightEndIn(w);
    return UiAt(
      left: side < 0 ? 0 : w - width,
      top: _endTop + _dy,
      child: UiStripArrow(
        side: side,
        enabled: more,
        onPressed: () => select(index + side),
        width: width,
        height: _endHeight,
        chevronY:
            UiCarouselLayout.cardTop +
            UiCarouselLayout.cardSize.height / 2 -
            _endTop,
      ),
    );
  }
}

/// A card with its picture in the colour holder's frame, its season's tag
/// and its label under it. The [current] card, the selection, has a white
/// frame and a bright label whether or not it has the focus; the card under
/// the mouse has the menus' focus look in its place, its label bright too,
/// and the current card keeps its own look while the mouse is on another.
class _Card extends StatelessWidget {
  const _Card({
    super.key,
    required this.card,
    required this.current,
    required this.node,
    required this.autofocus,
    required this.onSelected,
    required this.onAdjust,
    required this.onPressed,
  });

  final UiCarouselCard card;
  final bool current;
  final FocusNode node;
  final bool autofocus;
  final VoidCallback onSelected, onPressed;
  final void Function(int step) onAdjust;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    const s = UiCarouselLayout.cardSize;
    return UiControl(
      focusNode: node,
      autofocus: autofocus,
      hoverFocus: false,
      onSelected: onSelected,
      onAdjust: onAdjust,
      onPressed: onPressed,
      builder: (context, _) {
        final hovered = UiHover.of(context);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              top: 0,
              width: s.width * px,
              height: s.height * px,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (card.image case final i?)
                    if (card.unavailable)
                      ColorFiltered(
                        colorFilter: const ColorFilter.matrix(_greyed),
                        child: UiImage(i, cover: true),
                      )
                    else
                      UiImage(i, cover: true)
                  else
                    const ColoredBox(color: Color(0xFF202020)),
                  UiSliceBox(
                    const UiSlice(
                      'ui_carouselElement_colorHolder',
                      Rect.fromLTRB(0, 0, 1, 1),
                      border: EdgeInsets.all(4),
                    ),
                    tint: current && !hovered
                        ? const Color(0xFFFFFFFF)
                        : const Color(0xFF000000),
                  ),
                  // The card under the mouse has the menus' focus look,
                  // which a click turns into the selection.
                  UiFocusFrame(on: hovered, child: const SizedBox.expand()),
                ],
              ),
            ),
            if (card.tag.isNotEmpty)
              Positioned(
                left: 12 * px,
                top: 10 * px,
                child: UiText(card.tag, style: _Styles.tag, maxLines: 1),
              ),
            Positioned(
              left: -20 * px,
              right: -20 * px,
              top: (UiCarouselLayout.labelTop - UiCarouselLayout.cardTop) * px,
              child: Center(
                child: UiText(
                  card.label,
                  style: _Styles.label.copyWith(
                    color: current
                        ? const Color(0xFFFFFFFF)
                        : hovered
                        ? const Color.fromRGBO(255, 255, 255, 0.85)
                        : const Color.fromRGBO(255, 255, 255, 0.35),
                  ),
                  width: s.width + 40,
                  maxLines: 1,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The carousel's main action, S2's main button with its label.
class _ActionButton extends StatelessWidget {
  const _ActionButton({
    super.key,
    required this.button,
    required this.node,
    required this.onAdjust,
  });

  final UiMenuButton button;
  final FocusNode node;
  final void Function(int step) onAdjust;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    const s = UiCarouselLayout.actionSize;
    return UiControl(
      focusNode: node,
      enabled: !button.locked,
      onPressed: button.onPressed,
      onAdjust: onAdjust,
      builder: (context, selected) => SizedBox(
        width: s.width * px,
        height: s.height * px,
        child: UiFocusFrame(
          on: selected,
          locked: button.locked,
          child: UiSliceBox(
            _mainButton,
            state: button.locked ? 2 : 0,
            child: Center(
              child: UiText(
                button.label,
                style: _Styles.action.copyWith(
                  color: selected
                      ? const Color(0xFFFFFFFF)
                      : const Color.fromRGBO(204, 204, 204, 1),
                ),
                width: s.width - 40,
                maxLines: 1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
