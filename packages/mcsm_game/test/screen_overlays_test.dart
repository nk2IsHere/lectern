import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

// The overlay manager against the exe's rules (formats/s2/overlays.md):
// the save indicator's minimum display, its sprite cells, and the loading
// screen's fades.

const _dt = 1 / 30;

OverlaySprite _sprite({int columns = 4, int count = 16, double speed = 24}) =>
    OverlaySprite(
      texture: 'icon',
      columns: columns,
      rows: columns,
      spriteSize: const [1.45, 1.3],
      position: const [0.871, 0.37],
      size: const [0.075, 0.15],
      start: 0,
      count: count,
      speed: speed,
      loop: true,
      blend: 1,
    );

ScreenOverlays _overlays() => ScreenOverlays(
  (file) => switch (file) {
    'save.overlay' => OverlayData(
      minDisplay: 1.5,
      fade: 0.5,
      sprites: [_sprite()],
    ),
    'loading.overlay' => OverlayData(
      minDisplay: 1.5,
      fade: 0.75,
      background: 'black',
      sprites: [_sprite(columns: 3, count: 8, speed: 8)],
    ),
    _ => null,
  },
);

void main() {
  test('a save shows the indicator for its minimum display time', () {
    final o = _overlays()
      ..show('save.overlay', 1)
      ..show('save.overlay', 2);
    var frames = 0;
    for (var k = 0; k < 120; k++) {
      o
        ..render(_dt)
        ..afterRender();
      if (o.quads.isNotEmpty) frames++;
    }
    // 1.5 s at 1/30 s, the last frame's time left below one step.
    expect(frames, 45);
    expect(o.isShowing('save.overlay'), isFalse);
  });

  test('the sprite steps its cells at its speed and sits at its place', () {
    final o = _overlays()..show('save.overlay', 1);
    final cells = <List<double>>[];
    for (var k = 0; k < 4; k++) {
      o.render(_dt);
      cells.add(o.quads.single.uv);
    }
    // 24 fps over 1/30 s frames: cells 0, 1, 2, 3 (times 1/30 … 4/30).
    expect(cells.map((uv) => uv[0]), [0, 0.25, 0.5, 0.75]);
    final q = o.quads.single;
    expect(q.rect[0], closeTo(0.871, 1e-6));
    expect(q.rect[2], closeTo(0.075 * 1.45, 1e-6));
  });

  test('a missing overlay does nothing', () {
    final o = _overlays()..show('none.overlay', 0);
    o.render(_dt);
    expect(o.quads, isEmpty);
    expect(o.isShowing('none.overlay'), isFalse);
  });

  test('the loading screen fades the frame out, itself in, then back', () {
    final o = _overlays()..show('loading.overlay', 0);
    List<String> kinds() => [for (final q in o.quads) q.texture ?? 'fill'];
    o.render(_dt);
    expect(o.quads, isEmpty);
    // To black over the fade time.
    o.render(_dt);
    expect(kinds(), ['fill']);
    expect(o.quads.single.color[3], closeTo(1 / 22.5, 1e-4));
    for (var k = 0; k < 30; k++) {
      o.render(_dt);
    }
    // The overlay's background and icon fade in, then hold.
    expect(kinds(), ['black', 'icon']);
    for (var k = 0; k < 30; k++) {
      o.render(_dt);
    }
    expect(o.quads.last.color[3], 1);
    o.hideLater('loading.overlay');
    for (var k = 0; k < 4; k++) {
      o.afterRender();
    }
    // The hide lands in the frame's overlay pass, after its fade step;
    // from the next frame black lies under the overlay as it fades, then
    // the black fades away.
    o
      ..render(_dt)
      ..render(_dt);
    expect(kinds(), ['fill', 'black', 'icon']);
    for (var k = 0; k < 22; k++) {
      o.render(_dt);
    }
    expect(kinds().first, 'fill');
    for (var k = 0; k < 30; k++) {
      o
        ..render(_dt)
        ..afterRender();
    }
    expect(o.quads, isEmpty);
    expect(o.isShowing('loading.overlay'), isFalse);
  });
}
