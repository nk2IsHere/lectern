part of 'game_menu.dart';

// The main page's art: the game's logo, the shade under the logo row, the
// row of the makers' logos and the live backdrop's cover of the view.

/// The main page's places in reference pixels. The list's buttons and the
/// logo row keep [_mainMargin] from the view's left and right edges. The
/// game's logo starts at [_mainTop], [_mainLogoGap] above the first button.
const _mainMargin = UiSpace.margin;
const _mainTop = 124.0;
const _mainLogoHeight = 136.0;
const _mainLogoGap = 64.0;

/// The first row's top: the list button's stone starts 13 reference pixels
/// into its row.
const _mainListTop = _mainTop + _mainLogoHeight + _mainLogoGap - 13;

/// The game's Minecraft: Story Mode logo, [_mainLogoHeight] reference
/// pixels high. S1's title mesh is 5.12 by 1.65 units over the texture's
/// rows from 0.206 to 0.767 [SRC S1 ui_menu_title.d3dmesh].
class _GameTitle extends StatelessWidget {
  const _GameTitle();

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return SizedBox(
      width: _mainLogoHeight * 5.12 / 1.651 * px,
      height: _mainLogoHeight * px,
      child: const UiImage(
        'ui_menu_title',
        region: Rect.fromLTRB(0, 0.2059, 1, 0.7666),
        fallback: Color(0x00000000),
      ),
    );
  }
}

/// A light shade from black at the view's bottom to transparent 1024
/// reference pixels above it, the menus' dimming shade under the logo row.
class _BottomShade extends StatelessWidget {
  const _BottomShade();

  @override
  Widget build(BuildContext context) => Positioned(
    left: 0,
    right: 0,
    bottom: 0,
    height: 1024 * UiScale.of(context),
    child: IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: UiShade.dim(const Color(0xE6000000), hold: 0.06),
            stops: UiShade.dimStops(hold: 0.06),
          ),
        ),
      ),
    ),
  );
}

/// A logo of the logo row: its asset, its picture's size in pixels and the
/// rows of its main word in the picture, which set its size and its height
/// in the row.
typedef _RowLogo = ({String asset, Size size, double top, double bottom});

/// The logo row's marks from the left [LOCAL the assets' pixels]:
/// prismarine's x-height, Telltale's x-height and Mojang's capitals without
/// the STUDIOS line.
const _rowLogos = <_RowLogo>[
  (asset: 'assets/prismarine.png', size: Size(1115, 222), top: 60, bottom: 164),
  (asset: 'assets/telltale.png', size: Size(1868, 258), top: 65, bottom: 198),
  (asset: 'assets/mojang.png', size: Size(1353, 320), top: 0, bottom: 208),
];

/// The height of each logo's main word in reference pixels, the gap between
/// the logos, and the line through the main words' middles, up from the
/// view's bottom. The row takes about 28 % of the width at 16:9, and its
/// lowest edge, Mojang's STUDIOS line, is the theme's large step above the
/// hint line under it.
const _rowWordHeights = [13.4, 14.8, 20.8];
const _rowGap = 29.0;
const _rowLine = 124.0;

/// The logo row at the view's bottom right, its last logo [_mainMargin]
/// from the right edge, the logos' main words centred on one line.
List<Widget> _logoRow() {
  final out = <Widget>[];
  var right = _mainMargin;
  for (var i = _rowLogos.length - 1; i >= 0; i--) {
    final l = _rowLogos[i];
    final k = _rowWordHeights[i] / (l.bottom - l.top);
    final w = l.size.width * k, h = l.size.height * k;
    final middle = (l.top + l.bottom) / 2 * k;
    out.add(
      UiAt(
        right: right,
        bottom: _rowLine - (h - middle),
        child: _Logo(l.asset, w, h),
      ),
    );
    right += w + _rowGap;
  }
  return out;
}

/// A logo of the app's assets, [w] by [h] reference pixels.
class _Logo extends StatelessWidget {
  const _Logo(this.asset, this.w, this.h);

  final String asset;
  final double w, h;

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    return IgnorePointer(
      child: Image.asset(
        asset,
        width: w * px,
        height: h * px,
        // The logos are pictures of a higher resolution than drawn.
        filterQuality: FilterQuality.medium,
        fit: BoxFit.contain,
      ),
    );
  }
}

/// [child] at 16:9, scaled to cover the menu's view and cut to it, as the
/// still key art covers it.
class _Cover extends StatelessWidget {
  const _Cover(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final w = c.maxWidth > c.maxHeight * 16 / 9
          ? c.maxWidth
          : c.maxHeight * 16 / 9;
      return ClipRect(
        child: OverflowBox(
          minWidth: w,
          maxWidth: w,
          minHeight: w * 9 / 16,
          maxHeight: w * 9 / 16,
          child: child,
        ),
      );
    },
  );
}

extension _BrightnessPage on GameMenuState {
  /// The brightness calibration, which keeps the value shown when it
  /// closes.
  Widget _brightness() {
    final o = widget.options;
    final v = brightnessOf(o.renderPrefs);
    return UiView(
      fill: true,
      background: const ColoredBox(color: Color(0xFF000000)),
      child: FocusScope(
        autofocus: true,
        child: BrightnessSetup(
          value: v,
          onChanged: (x) => o.onRenderPref(brightnessKey, brightnessValue(x)),
          onDone: () {
            o.onRenderPref(brightnessKey, brightnessValue(v));
            back();
          },
        ),
      ),
    );
  }
}
