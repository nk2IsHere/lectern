// A screen that a mod's program draws, in the layer of the game's screens.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lectern_mod/host.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

final class _Mod extends Player {
  _Mod(this.draws);

  final void Function(ScreenValues v, Drawing to) draws;
  int drawn = 0;

  @override
  List<String> get screens => const ['sign'];

  @override
  void drawScreen(String name, ScreenValues values, Drawing to) {
    drawn++;
    draws(values, to);
  }
}

final class _Orders implements PlayerOrders {
  @override
  void noSuchMethod(Invocation invocation) {}
}

void main() {
  late _Mod mod;
  late PlayerHost host;
  final model = UiModel(), replica = UiReplica(), kit = UiKit(UiAssets.empty());
  const size = Size(960, 540);

  Future<void> pump(
    WidgetTester tester,
    void Function(ScreenValues v, Drawing to) draws, {
    String owner = '',
  }) async {
    host = PlayerHost.direct(
      () => mod = _Mod(draws),
      _Orders(),
      folders: const ModFolders(own: '', data: '', cache: ''),
      log: fail,
    );
    addTearDown(host.leave);
    UiScreens.register({
      'm.sign': (c) => DrawnScreen(c, id: 'm', mod: host, index: 0),
    });
    addTearDown(() => UiScreens.unregister('m.sign'));
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    if (model.takeDelta() case final d?) replica.apply(d);
    await tester.pumpWidget(
      UiActiveInputScope(
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: RepaintBoundary(
            key: const Key('all'),
            child: UiLayer(
              ui: replica,
              owner: owner,
              kit: ValueNotifier(kit),
              screenOf: (s) => Offset.zero & s,
              post: (_) {},
            ),
          ),
        ),
      ),
    );
  }

  setUp(() {
    model.clear();
    model.open('m.sign');
  });

  Future<Uint8List> shot(WidgetTester tester) async =>
      (await tester.runAsync(() async {
        final boundary =
            tester.renderObject(find.byKey(const Key('all')))
                as RenderRepaintBoundary;
        final image = await boundary.toImage();
        return (await image.toByteData())!.buffer.asUint8List();
      }))!;

  /// The pixels that [paint] gives on a canvas of Flutter.
  Future<Uint8List> plain(
    WidgetTester tester,
    void Function(Canvas c) paint,
  ) async => (await tester.runAsync(() async {
    final r = ui.PictureRecorder();
    paint(Canvas(r));
    final image = await r.endRecording().toImage(960, 540);
    return (await image.toByteData())!.buffer.asUint8List();
  }))!;

  testWidgets('every shape is the one of the canvas', (tester) async {
    final hole = Shape()..rect(-10, -10, 10, 10);
    final ring = Shape.without(Shape()..rect(-21, -20, 20, 22), hole);
    late (double, double, bool) view;
    await pump(tester, (v, to) {
      view = (to.width, to.scale, to.time.isNaN);
      to
        ..colour(0xC0336699)
        ..rect(101, 100, 303, 201)
        ..rect(350.5, 100, 400, 120.5, smooth: false)
        ..mix(1, 0.5, 0.25, 0.75)
        ..line(400, 400, 900, 455, 7)
        ..arc(700, 700, 108, 0.3, 1.2, 2.5)
        ..begin()
        ..moveTo(1000, 100)
        ..lineTo(1100, 150)
        ..lineTo(1000, 200)
        ..close()
        ..fill()
        ..shade(0xFFFFFF, 0.4)
        ..stroke(5, roundCorners: true)
        ..push()
        ..shift(1500, 500)
        ..turn(0.4)
        ..resize(1.3)
        ..shape(ring)
        ..pop()
        ..inPixels = true
        ..rect(0, 500, 9, 509)
        ..inPixels = false
        ..rect(0, 0, 9, 9);
    });
    expect(view, (1920.0, 0.5, true));
    final expected = await plain(tester, (c) {
      final p = Paint()..color = const Color(0xC0336699);
      c
        ..save()
        ..scale(0.5)
        ..drawRect(const Rect.fromLTRB(101, 100, 303, 201), p)
        ..drawRect(
          const Rect.fromLTRB(350.5, 100, 400, 120.5),
          p..isAntiAlias = false,
        );
      const mixed = Color.from(alpha: 0.75, red: 1, green: 0.5, blue: 0.25);
      final way = Path()
        ..moveTo(1000, 100)
        ..lineTo(1100, 150)
        ..lineTo(1000, 200)
        ..close();
      const white = Color.fromRGBO(255, 255, 255, 0.4);
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..color = mixed;
      c
        ..drawLine(
          const Offset(400, 400),
          const Offset(900, 455),
          line..strokeWidth = 7,
        )
        ..drawArc(
          Rect.fromCircle(center: const Offset(700, 700), radius: 108),
          0.3,
          1.2,
          false,
          line..strokeWidth = 2.5,
        )
        ..drawPath(way, Paint()..color = mixed)
        ..drawPath(
          way,
          line
            ..strokeWidth = 5
            ..strokeJoin = StrokeJoin.round
            ..color = white,
        )
        ..save()
        ..translate(1500, 500)
        ..rotate(0.4)
        ..scale(1.3)
        ..drawPath(
          Path.combine(
            PathOperation.difference,
            Path()..addRect(const Rect.fromLTRB(-21, -20, 20, 22)),
            Path()..addRect(const Rect.fromLTRB(-10, -10, 10, 10)),
          ),
          Paint()..color = white,
        )
        ..restore()
        ..restore()
        ..drawRect(const Rect.fromLTRB(0, 500, 9, 509), Paint()..color = white)
        ..scale(0.5)
        ..drawRect(const Rect.fromLTRB(0, 0, 9, 9), Paint()..color = white);
    });
    expect(await shot(tester), expected);
  });

  testWidgets('a value that changes draws again, and the widgets stay', (
    tester,
  ) async {
    model.set('m.sign', 'bar', 'left', 0.5);
    await pump(tester, (v, to) {
      to
        ..rect(0, 0, 1920 * v.number('bar', 'left'), 100)
        ..text(v.text('bar', 'word') ?? 'none', 960, 500, ax: 0.5, ay: 1);
    });
    int alpha(Uint8List p, int x) => p[(20 * 960 + x) * 4 + 3];
    expect(find.text('none'), findsOneWidget);
    final at = tester.getRect(find.text('none'));
    expect((at.center.dx, at.bottom), (480, 250));
    var p = await shot(tester);
    expect((alpha(p, 470), alpha(p, 490)), (255, 0));
    final text = tester.widget(find.byType(UiText));
    Future<void> apply() async {
      replica.apply(model.takeDelta()!);
      await tester.pump(const Duration(milliseconds: 16));
    }

    model.set('m.sign', 'bar', 'left', 0.75);
    await apply();
    p = await shot(tester);
    expect((alpha(p, 700), alpha(p, 740)), (255, 0));
    expect(tester.widget(find.byType(UiText)), same(text));
    model.set('m.sign', 'bar', 'word', 'Hello');
    await apply();
    expect(find.text('Hello'), findsOneWidget);
    // Nothing changes, nothing is drawn.
    final drawn = mod.drawn;
    await tester.pump(const Duration(milliseconds: 16));
    expect(mod.drawn, drawn);
  });

  testWidgets('buttons and names of inputs follow the device', (tester) async {
    addTearDown(() => UiActiveInput.use(pad: false));
    await pump(tester, (v, to) {
      final device = to.pad ? InputDevice.pad : InputDevice.mouse;
      final code = to.pad ? 15 : 1;
      to
        ..button(device, code, 100, 100, height: 62)
        ..text('${Drawing.label(device, code)} strikes', 0, 0);
    });
    expect(find.text('Left Click strikes'), findsOneWidget);
    expect(tester.getTopLeft(find.byType(UiInputGlyph)), const Offset(50, 50));
    UiActiveInput.use(pad: true);
    await tester.pump();
    expect(find.text('RT strikes'), findsOneWidget);
    expect(
      tester.widget<UiInputGlyph>(find.byType(UiInputGlyph)).input,
      const UiInput.pad(15),
    );
  });

  testWidgets('a picture that the look lacks', (tester) async {
    await pump(tester, (v, to) {
      if (to.lacks('no_such')) {
        to.rect(200, 200, 300, 300);
      } else {
        to.picture('no_such', 0, 0, 100, 100, missing: 0xFF202020);
      }
    });
    int alpha(Uint8List p, int at) => p[(at * 960 + at) * 4 + 3];
    // Its place is dark until Lectern knows, and then the mod draws its own.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    final p = await shot(tester);
    expect((alpha(p, 20), alpha(p, 120)), (0, 255));
  });

  testWidgets('a drawing that moves by itself gets each frame', (tester) async {
    await pump(tester, (v, to) => to.again());
    final before = mod.drawn;
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(mod.drawn - before, 5);
  });

  testWidgets('the model of the mod itself has the name alone', (tester) async {
    model
      ..clear()
      ..open('sign');
    await pump(tester, (v, to) => to.rect(0, 0, 100, 100));
    expect(mod.drawn, 0);
    await pump(tester, (v, to) => to.rect(0, 0, 100, 100), owner: 'm');
    expect(mod.drawn, 1);
    // The mod ends while its screen is open.
    host.leave();
    UiScreens.unregister('m.sign');
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.byType(DrawnScreen), findsNothing);
  });
}
