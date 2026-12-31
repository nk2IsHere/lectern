// A screen over the game that a mod's program draws. The runs of its shapes and
// pictures are painted, and its texts, buttons and notes are the widgets that
// our own screens use.
import 'dart:typed_data';

import 'package:flutter/scheduler.dart' show SchedulerBinding, Ticker;
import 'package:flutter/widgets.dart';
import 'package:lectern_mod/host.dart';

import '../game/ui_active_input.dart';
import '../game/ui_layer.dart';
import '../mods/mod_screen_watch.dart' show ModScreenWatch, drawsNothing;
import '../settings/settings_binding.dart';
import '../settings/settings_data.dart';
import '../theme/ui_assets.dart';
import '../theme/ui_text.dart';
import '../theme/ui_theme.dart';
import 'drawing_painter.dart';
import 'drawn_stand_ins.dart';
import 'screen_feed.dart';

/// Makes the widget of a note in the look of the game's own.
typedef DrawnNoteBuilder =
    Widget Function({
      required String text,
      required String? icon,
      required double age,
      required double left,
      required double middle,
      required double way,
      required bool linear,
    });

/// The screen [index] of the mod [mod] with the id [id], filled from [c].
class DrawnScreen extends StatefulWidget {
  const DrawnScreen(
    this.c, {
    super.key,
    required this.id,
    required this.mod,
    required this.index,
  });

  final String id;

  final UiScreenContext c;
  final PlayerHost mod;
  final int index;

  /// Makes the notes, registered by the mod that has the game's screens.
  static DrawnNoteBuilder? note;

  @override
  State<DrawnScreen> createState() => _DrawnScreenState();
}

class _DrawnScreenState extends State<DrawnScreen>
    with SingleTickerProviderStateMixin {
  final _list = DrawnList(), _feed = ScreenFeed();
  final _repaint = UiTick();
  late DrawingBrush _brush = _newBrush();
  Ticker? _ticker;

  /// The widget of the last drawing, and the orders of its widgets with what
  /// else they show. A drawing with the same ones keeps it.
  Widget? _body;
  var _shown = Float64List(64);
  int _shownLength = -1;

  DrawingBrush _newBrush() => DrawingBrush(
    widget.mod.names,
    arrived: _repaint.tick,
    missing: (name) {
      widget.mod.missing(name);
      if (mounted) setState(() {});
    },
  );

  @override
  void initState() {
    super.initState();
    UiActiveInput.glyphs.addListener(_inputs);
    UiActiveInput.bound.addListener(_inputs);
  }

  @override
  void didUpdateWidget(DrawnScreen old) {
    super.didUpdateWidget(old);
    if (!identical(old.mod, widget.mod)) {
      _brush = _newBrush();
      _shownLength = -1;
    }
  }

  @override
  void dispose() {
    UiActiveInput.glyphs.removeListener(_inputs);
    UiActiveInput.bound.removeListener(_inputs);
    _ticker?.dispose();
    super.dispose();
  }

  void _inputs() => setState(() {});

  void _nextFrame(Duration _) {
    _ticker!.stop();
    setState(() {});
  }

  UiAssets? _assets;

  @override
  Widget build(BuildContext context) {
    final assets = UiTheme.of(context).assets;
    if (!identical(assets, _assets)) {
      if (_assets != null) widget.mod.picturesChanged();
      _assets = assets;
      _brush.assets = assets;
    }
    final c = widget.c, size = c.units.screen.size;
    _feed.screen = c.screen;
    final drew = widget.mod.draw(
      widget.index,
      _list,
      _feed,
      width: size.width,
      height: size.height,
      pad: UiActiveInput.pad,
      time: c.clock(),
    );
    if (_list.again || _waits(drew: drew)) {
      final t = _ticker ??= createTicker(_nextFrame);
      if (!t.isActive) t.start();
    }
    if (_sameWidgets(size)) {
      _repaint.tick();
      return _body!;
    }
    return _body = _newBody(size);
  }

  Duration? _emptySince;

  /// Gives the game's own screen its place back when this one stands in for it
  /// and failed, or stays empty where the player needs it. Returns whether an
  /// empty one still has time.
  bool _waits({required bool drew}) {
    final at = DrawnStandIns.of(widget.id);
    if (at == null) return false;
    final name = '${widget.id}.${widget.mod.screens[widget.index]}';
    if (!drew) {
      DrawnStandIns.fail(
        widget.id,
        name,
        widget.mod.endReason ?? 'Its drawing failed. The log has the error.',
      );
      return false;
    }
    if (_list.paints || !DrawnStandIns.answered.contains(name)) {
      _emptySince = null;
      return false;
    }
    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    if (now - (_emptySince ??= now) <= ModScreenWatch.patience) return true;
    DrawnStandIns.fail(widget.id, name, drawsNothing);
    return false;
  }

  int _at = 0;
  bool _same = false;

  /// Whether the widgets are those of the last drawing. Keeps the new ones.
  bool _sameWidgets(Size size) {
    final list = _list, w = list.words;
    // The size, the inputs, the texts and up to six words beside a widget's own.
    var need = 7 + list.count;
    for (var i = 0; i < list.count; i++) {
      if (list[i].isWidget) need += list[i].to - list[i].from + 5;
    }
    _same = need == _shownLength;
    if (_shown.length < need) {
      // alloc: more widgets than before
      _shown = Float64List(need * 2);
      _same = false;
    }
    _shownLength = need;
    _at = 0;
    _keep(size.width);
    _keep(size.height);
    final glyphs = UiActiveInput.glyphs.value;
    _keep(glyphs.pad ? 1 + glyphs.style.index.toDouble() : 0);
    _keep(UiActiveInput.bound.value.revision.toDouble());
    _keep(UiActiveInput.fight.revision.toDouble());
    _keep(widget.mod.names.version.toDouble());
    _keep(list.count.toDouble());
    for (var i = 0; i < list.count; i++) {
      final p = list[i];
      _keep(p.isWidget ? 1 : 0);
      if (!p.isWidget) continue;
      _keep(p.inPixels ? 1 : 0);
      for (var k = 0; k < 4; k++) {
        _keep(p.colour[k]);
      }
      for (var k = p.from; k < p.to; k++) {
        _keep(w[k]);
      }
    }
    return _same;
  }

  void _keep(double v) {
    if (_shown[_at] != v) {
      _shown[_at] = v;
      _same = false;
    }
    _at++;
  }

  // alloc-cold: other texts or buttons than in the drawing before
  Widget _newBody(Size size) => IgnorePointer(
    child: Stack(
      children: [
        for (var i = 0; i < _list.count; i++)
          if (_list[i].isWidget)
            _widget(_list[i], size)
          else
            Positioned.fill(
              child: CustomPaint(
                size: Size.infinite,
                painter: DrawingPainter(_brush, _list, i, repaint: _repaint),
              ),
            ),
      ],
    ),
  );

  Widget _widget(DrawnPart part, Size size) {
    final w = _list.words, at = part.from, texts = widget.mod.names.texts;
    final k = part.inPixels ? 1.0 : size.height / 1080;
    switch (w[at].toInt()) {
      case DrawOp.words:
        final c = part.colour, wrap = w[at + 10];
        return _placed(
          Offset(w[at + 3] * k, w[at + 4] * k),
          w[at + 5],
          w[at + 6],
          Opacity(
            opacity: w[at + 9].clamp(0, 1),
            child: UiText(
              withInputs(texts[w[at + 1].toInt()]),
              style: UiTextStyle(
                font: texts[w[at + 2].toInt()],
                color: Color.from(
                  alpha: c[3],
                  red: c[0],
                  green: c[1],
                  blue: c[2],
                ),
                glyphScale: w[at + 7],
                shadowHeight: w[at + 8],
              ),
              width: wrap > 0 ? wrap : null,
              align: UiAlign.values[w[at + 11].toInt()],
            ),
          ),
        );
      case DrawOp.button:
        final input = _boundTo(
          w[at + 1].toInt(),
          w[at + 2].toInt(),
          fight: w[at + 3] != 0,
        );
        if (input == null) return const SizedBox.shrink();
        return _placed(
          Offset(w[at + 4] * k, w[at + 5] * k),
          0,
          0,
          UiInputGlyph(input, height: w[at + 6]),
        );
      default:
        final icon = w[at + 2].toInt();
        return DrawnScreen.note?.call(
              text: withInputs(texts[w[at + 1].toInt()]),
              icon: icon < 0 ? null : texts[icon],
              age: w[at + 3],
              left: w[at + 4],
              middle: w[at + 5],
              way: w[at + 6],
              linear: widget.c.linearBlend,
            ) ??
            const SizedBox.shrink();
    }
  }

  static Widget _placed(Offset at, double ax, double ay, Widget child) =>
      ax == 0 && ay == 0
      ? Positioned(left: at.dx, top: at.dy, child: child)
      : Positioned.fill(
          child: CustomSingleChildLayout(
            delegate: _Beside(at, ax, ay),
            child: child,
          ),
        );
}

/// The input that the player set for the game's input [code] of [device], or
/// null where the player took it away.
UiInput? _boundTo(int device, int code, {required bool fight}) =>
    (fight ? UiActiveInput.fight : UiActiveInput.bound.value).shown(
      UiInput(switch (InputDevice.values[device]) {
        InputDevice.key => UiInputKind.key,
        InputDevice.mouse => UiInputKind.mouse,
        InputDevice.pad => UiInputKind.pad,
      }, code),
    );

final _label = RegExp('\uE000([kmp])([fg])([0-9]+)\uE001');

// alloc-cold: a text once as it comes or as the inputs change
/// [text] with the names of the inputs that `Drawing.label` stands for.
String withInputs(String text) => text.contains('\uE000')
    ? text.replaceAllMapped(_label, (m) {
        final bound = _boundTo(
          'kmp'.indexOf(m[1]!),
          int.parse(m[3]!),
          fight: m[2] == 'f',
        );
        return bound == null
            ? 'A key of your own'
            : uiInputLabel(bound, UiActiveInput.style);
      })
    : text;

/// Puts the point of its child that is the shares [ax] and [ay] of its size away
/// from its upper left at [at].
class _Beside extends SingleChildLayoutDelegate {
  _Beside(this.at, this.ax, this.ay);

  final Offset at;
  final double ax, ay;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      const BoxConstraints();

  @override
  Offset getPositionForChild(Size size, Size child) =>
      Offset(at.dx - child.width * ax, at.dy - child.height * ay);

  @override
  bool shouldRelayout(_Beside old) =>
      old.at != at || old.ax != ax || old.ay != ay;
}
