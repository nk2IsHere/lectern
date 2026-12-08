// S2's UI pieces as regions of its textures and their measures. A measure
// is in reference pixels (1080 lines of the 16:9 view). The UI camera shows
// 19.2 by 10.8 units, so a unit is 100 reference pixels
// [SRC cam_ui.prop at 41 units, ui_letterbox.scene's 19.2 by 10.8 fills].
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'ui_theme.dart';

/// Reference pixels per unit of S2's UI scenes.
const uiUnit = 100.0;

/// A region of a season texture, drawn as a nine-slice. [src] is in
/// texture coordinates from 0 to 1 and [border] holds the texels at each
/// side that keep their shape. The region of state n is [src] moved by n
/// times [stateStep], in texture coordinates. A border texel is [texelPx]
/// reference pixels, or as many as the region's height on screen gives
/// when null. A [whole] slice puts the edges between its pieces on whole
/// device pixels.
@immutable
class UiSlice {
  const UiSlice(
    this.texture,
    this.src, {
    this.border = EdgeInsets.zero,
    this.stateStep = Offset.zero,
    this.texelPx,
    this.whole = false,
  });

  final String texture;
  final Rect src;
  final EdgeInsets border;
  final Offset stateStep;
  final double? texelPx;

  /// Two pieces that meet inside a pixel each cover part of it. The view
  /// behind a light window then shows through as a dark line.
  final bool whole;
}

/// The pieces, each from the mesh that draws it in the S2 UI scenes.
abstract final class UiSkin {
  /// `ui_listButton_background.d3dmesh`, 6.7 by 0.9 units. Its four states
  /// are a quarter of the texture apart, in the order normal, selected,
  /// locked, locked and selected.
  static const listButton = UiSlice(
    'ui_listButton_background',
    Rect.fromLTRB(0, 0.0372, 1, 0.213),
    border: EdgeInsets.symmetric(horizontal: 14),
    stateStep: Offset(0, 0.25),
  );
  static const listButtonSize = Size(6.7 * uiUnit, 0.9 * uiUnit);

  /// `ui_listButton_wideBackground.d3dmesh`, the toggles' and sliders' row
  /// of 12 by 0.929 units.
  static const wideButton = UiSlice(
    'ui_listButton_wideBackground',
    Rect.fromLTRB(0, 0.03, 1, 0.2114),
    border: EdgeInsets.symmetric(horizontal: 14),
    stateStep: Offset(0, 0.25),
  );
  static const wideButtonSize = Size(12 * uiUnit, 0.9288 * uiUnit);

  /// `ui_legendButton.d3dmesh`, a three-part button with its selected state
  /// half the texture lower. The button's box is texels 99 to 157 across
  /// and 36 to 92 down. The selected state's yellow frame reaches 4 texels
  /// further on each side. The region holds the frame, which a legend
  /// button draws [legendFrame] texels outside its box.
  static const legendButton = UiSlice(
    'ui_legendButton',
    Rect.fromLTRB(95 / 256, 32 / 256, 161 / 256, 96 / 256),
    border: EdgeInsets.all(12),
    stateStep: Offset(0, 0.5),
  );
  static const legendFrame = 4.0;

  /// `ui_dialogBox_window.d3dmesh`, the popup window of 9.04 by 6.44 units.
  /// It is a nine-slice of `ui_popupWindow` whose borders are a fifth of the
  /// texture and 0.17 units on screen.
  static const popupWindow = UiSlice(
    'ui_popupWindow',
    Rect.fromLTRB(0, 0, 1, 1),
    border: EdgeInsets.all(12.8),
    texelPx: 0.17 * uiUnit / 12.8,
    whole: true,
  );
  static const popupWindowSize = Size(9.04 * uiUnit, 6.44 * uiUnit);

  /// `ui_dialogBox_button.d3dmesh`, a popup's button of 5.12 by 1.09 units
  /// with its selected state a quarter of the texture lower.
  static const popupButton = UiSlice(
    'ui_dialogBox_button',
    Rect.fromLTRB(0, 0.0205, 1, 0.2338),
    border: EdgeInsets.symmetric(horizontal: 12),
    stateStep: Offset(0, 0.25),
  );
  static const popupButtonSize = Size(5.12 * uiUnit, 1.09 * uiUnit);

  /// `ui_listSlider_bar.d3dmesh`, 5.42 by 0.56 units.
  static const sliderBar = UiSlice(
    'ui_listSlider_bar',
    Rect.fromLTRB(0, 0, 1, 1),
  );
  static const sliderBarSize = Size(5.42 * uiUnit, 0.56 * uiUnit);
  static const sliderHandleSize = 0.64 * uiUnit;

  /// The pause menu's and the settings' background, the main menu's grass.
  /// The dirt texture with its dark edges is drawn once over its mesh of
  /// 19.7 by 11.1 units centred on the view, point sampled [ORACLE ep201
  /// main menu settings at 1280x800, one dark edge at each side of the view
  /// and blocks of 16 pixels, 80 blocks across the texture's width and 44.5
  /// down its height].
  static const dirt = 'ui_menuPause_background';
  static const dirtSize = Size(19.7 * uiUnit, 11.1 * uiUnit);
  static const grass = 'ui_menuMainBig_backgroundTexture';

  /// The textures the kit draws, loaded with the kit.
  static const textures = [
    'ui_listButton_background',
    'ui_listButton_wideBackground',
    'ui_legendButton',
    'ui_popupWindow',
    'ui_popupOverlay',
    'ui_dialogBox_button',
    'ui_listSlider_bar',
    'ui_listSlider_handle',
    'ui_listSlider_handleSelected',
    'ui_listToggle_arrow',
    'ui_legend_backIcon',
    'ui_legend_iconContinue',
    'ui_legend_iconExit',
    'ui_legend_faceButtonDown',
    'ui_legend_faceButtonRight',
    'ui_legend_faceButtonLeft',
    'ui_legend_faceButtonUp',
    'ui_legend_shoulderButtonLeft',
    'ui_legend_shoulderButtonRight',
    'ui_notification_controllerDPad',
    'ui_legend_triggerButtonLeft',
    'ui_legend_triggerButtonRight',
    'ui_notification_mouseLeftClick',
    'ui_notification_mouseRightClick',
    'ui_listButton_lock',
    'ui_fill',
    'ui_stats_tabBackground',
    'ui_carouselTab_shoulderButtonLeft',
    'ui_carouselTab_shoulderButtonRight',
    dirt,
    grass,
  ];
}

/// S2's dirt background of the pause and settings menus, the texture over
/// [UiSkin.dirtSize] centred on the view of a [UiView].
class UiDirt extends StatelessWidget {
  const UiDirt({super.key});

  @override
  Widget build(BuildContext context) {
    final px = UiScale.of(context);
    const s = UiSkin.dirtSize;
    return Stack(
      children: [
        Positioned(
          left: (uiReferenceWidth - s.width) / 2 * px,
          top: (uiReferenceHeight - s.height) / 2 * px,
          width: s.width * px,
          height: s.height * px,
          child: const UiImage(UiSkin.dirt, nearest: true),
        ),
      ],
    );
  }
}

/// Draws state [state] of [slice] into [dst] on [canvas], a border texel
/// [borderScale] logical pixels.
void paintUiSlice(
  Canvas canvas,
  ui.Image image,
  UiSlice slice,
  Rect dst, {
  int state = 0,
  double borderScale = 1,
  Paint? paint,
}) {
  final p = paint ?? (Paint()..filterQuality = FilterQuality.low);
  final w = image.width.toDouble(), h = image.height.toDouble();
  final s = slice.src.shift(slice.stateStep * state.toDouble());
  final src = Rect.fromLTRB(s.left * w, s.top * h, s.right * w, s.bottom * h);
  final b = slice.border;
  if (b == EdgeInsets.zero) {
    canvas.drawImageRect(image, src, dst, p);
    return;
  }
  final k = borderScale;
  final xs = [src.left, src.left + b.left, src.right - b.right, src.right];
  final ys = [src.top, src.top + b.top, src.bottom - b.bottom, src.bottom];
  final dl = b.left * k, dr = b.right * k, dt = b.top * k, db = b.bottom * k;
  final m = slice.whole ? canvas.getTransform() : null;
  double whole(double v, double scale, double shift) =>
      scale == 0 ? v : ((v * scale + shift).roundToDouble() - shift) / scale;
  double wx(double v) => m == null ? v : whole(v, m[0], m[12]);
  double wy(double v) => m == null ? v : whole(v, m[5], m[13]);
  final xd = [dst.left, wx(dst.left + dl), wx(dst.right - dr), dst.right];
  final yd = [dst.top, wy(dst.top + dt), wy(dst.bottom - db), dst.bottom];
  for (var j = 0; j < 3; j++) {
    for (var i = 0; i < 3; i++) {
      if (xs[i + 1] <= xs[i] || ys[j + 1] <= ys[j]) continue;
      if (xd[i + 1] <= xd[i] || yd[j + 1] <= yd[j]) continue;
      canvas.drawImageRect(
        image,
        Rect.fromLTRB(xs[i], ys[j], xs[i + 1], ys[j + 1]),
        Rect.fromLTRB(xd[i], yd[j], xd[i + 1], yd[j + 1]),
        p,
      );
    }
  }
}

/// A [UiSlice] filling its box in state [state]. Without the texture it
/// draws [fallback].
class UiSliceBox extends StatelessWidget {
  const UiSliceBox(
    this.slice, {
    super.key,
    this.state = 0,
    this.opacity = 1,
    this.fallback = const Color(0xFF555555),
    this.tint,
    this.nearest = false,
    this.child,
  });

  final UiSlice slice;
  final int state;
  final double opacity;
  final Color fallback;

  /// A colour the texture is multiplied with.
  final Color? tint;

  /// The texels draw point sampled, each a sharp block at any scale, as
  /// the menus draw their pixel art.
  final bool nearest;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final image = UiTheme.of(context).assets.image(slice.texture);
    final px = UiScale.of(context);
    return CustomPaint(
      painter: _SlicePainter(
        image,
        slice,
        state,
        opacity,
        fallback,
        tint,
        px,
        nearest,
      ),
      child: child,
    );
  }
}

class _SlicePainter extends CustomPainter {
  _SlicePainter(
    this.image,
    this.slice,
    this.state,
    this.opacity,
    this.fallback,
    this.tint,
    this.px,
    this.nearest,
  );

  final ui.Image? image;
  final UiSlice slice;
  final int state;
  final double opacity;
  final Color fallback;
  final Color? tint;
  final double px;
  final bool nearest;

  @override
  void paint(Canvas canvas, Size size) {
    final dst = Offset.zero & size;
    final i = image;
    if (i == null) {
      canvas.drawRect(
        dst,
        Paint()..color = fallback.withValues(alpha: opacity),
      );
      return;
    }
    // Without its own texel size a texel of the region's height maps to
    // the box's height.
    final texelsHigh = slice.src.height * i.height;
    final k = slice.texelPx != null
        ? slice.texelPx! * px
        : texelsHigh <= 0
        ? px
        : size.height / texelsHigh;
    paintUiSlice(
      canvas,
      i,
      slice,
      dst,
      state: state,
      borderScale: k,
      paint: Paint()
        ..filterQuality = nearest ? FilterQuality.none : FilterQuality.low
        ..color = Color.fromRGBO(255, 255, 255, opacity)
        ..colorFilter = tint == null
            ? null
            : ColorFilter.mode(tint!, BlendMode.modulate),
    );
  }

  @override
  bool shouldRepaint(_SlicePainter old) =>
      old.image != image ||
      old.slice != slice ||
      old.state != state ||
      old.opacity != opacity ||
      old.nearest != nearest ||
      old.tint != tint ||
      old.px != px;
}

/// A season texture filling its box. It is stretched, or kept in aspect and
/// covering the box with [cover], or repeated at [texelPx] reference pixels
/// a texel. With [region], in texture coordinates from 0 to 1, that part of
/// the texture is stretched over the box.
class UiImage extends StatelessWidget {
  const UiImage(
    this.texture, {
    super.key,
    this.cover = false,
    this.texelPx,
    this.region,
    this.nearest = false,
    this.opacity = 1,
    this.fallback = const Color(0xFF000000),
  });

  final String texture;
  final bool cover;
  final double? texelPx;
  final Rect? region;

  /// Samples the nearest texel, as the game's point-sampled UI textures.
  final bool nearest;
  final double opacity;
  final Color fallback;

  @override
  Widget build(BuildContext context) {
    final assets = UiTheme.of(context).assets;
    final loaded = assets.image(texture);
    if (loaded != null) return _image(context, loaded);
    return FutureBuilder<ui.Image?>(
      future: assets.loadImage(texture),
      builder: (context, snap) => snap.data == null
          ? ColoredBox(color: fallback)
          : _image(context, snap.data!),
    );
  }

  Widget _image(BuildContext context, ui.Image i) {
    // A picture drawn smaller than its texels, such as an episode's card,
    // samples its mipmaps. Plain linear sampling of every few texels
    // aliases.
    final quality = nearest ? FilterQuality.none : FilterQuality.medium;
    if (texelPx case final t?) {
      return CustomPaint(
        painter: _TilePainter(i, t * UiScale.of(context), quality, opacity),
        size: Size.infinite,
      );
    }
    if (region case final r?) {
      return CustomPaint(
        painter: _RegionPainter(i, r, quality, opacity),
        size: Size.infinite,
      );
    }
    return Opacity(
      opacity: opacity,
      child: RawImage(
        image: i,
        fit: cover ? BoxFit.cover : BoxFit.fill,
        filterQuality: quality,
      ),
    );
  }
}

class _TilePainter extends CustomPainter {
  _TilePainter(this.image, this.scale, this.quality, this.opacity);

  final ui.Image image;
  final double scale;
  final FilterQuality quality;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    // Tiled from the box's centre, as a quad centred on the view.
    final m = Matrix4.identity()
      ..translateByDouble(
        size.width / 2 - image.width * scale / 2,
        size.height / 2 - image.height * scale / 2,
        0,
        1,
      )
      ..scaleByDouble(scale, scale, 1, 1);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..color = Color.fromRGBO(255, 255, 255, opacity)
        ..shader = ImageShader(
          image,
          TileMode.repeated,
          TileMode.repeated,
          m.storage,
          filterQuality: quality,
        ),
    );
  }

  @override
  bool shouldRepaint(_TilePainter old) =>
      old.image != image || old.scale != scale || old.opacity != opacity;
}

class _RegionPainter extends CustomPainter {
  _RegionPainter(this.image, this.region, this.quality, this.opacity);

  final ui.Image image;
  final Rect region;
  final FilterQuality quality;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final w = image.width.toDouble(), h = image.height.toDouble();
    canvas.drawImageRect(
      image,
      Rect.fromLTRB(
        region.left * w,
        region.top * h,
        region.right * w,
        region.bottom * h,
      ),
      Offset.zero & size,
      Paint()
        ..filterQuality = quality
        ..color = Color.fromRGBO(255, 255, 255, opacity),
    );
  }

  @override
  bool shouldRepaint(_RegionPainter old) =>
      old.image != image ||
      old.region != region ||
      old.quality != quality ||
      old.opacity != opacity;
}

/// The menus' one focus look over [child] while [on]: a subtle grey fill and
/// the selection's yellow frame, as rows, tabs, buttons and the values of a
/// dropdown show the focus. A [locked] control's fill is dark.
class UiFocusFrame extends StatelessWidget {
  const UiFocusFrame({
    super.key,
    required this.on,
    required this.child,
    this.locked = false,
  });

  final bool on, locked;
  final Widget child;

  static const frame = Color(0xFFFFFF88);

  /// The grey that the focus look lays over a control.
  static const fill = Color(0x26FFFFFF);

  @override
  Widget build(BuildContext context) {
    if (!on) return child;
    final px = UiScale.of(context);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: locked ? const Color(0x40000000) : fill,
                border: Border.all(color: frame, width: 3 * px),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
