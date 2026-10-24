import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

TtLight light(
  String name, {
  int type = 1,
  double minD = 0,
  double maxD = 10,
  double wrap = 0,
  Vector4? color,
  double intensity = 1,
  double dimmer = 1,
  bool key = false,
  bool dynamicOnLightmap = false,
  Set<String> groups = const {'g'},
  Vector3? at,
}) => TtLight(
  name: name,
  type: type,
  groups: groups,
  color: color ?? Vector4(1, 1, 1, 1),
  colorDark: Vector4(0, 0, 0, 1),
  intensity: intensity,
  dimmer: dimmer,
  colorCorrection: 0,
  diffuseIntensity: 1,
  specularIntensity: 1,
  minDistance: minD,
  maxDistance: maxD,
  wrap: wrap,
  on: true,
  dynamicOnLightmap: dynamicOnLightmap,
  keyLight: key,
)..position = at ?? Vector3.zero();

void main() {
  test('falloff and wrap constants (LRE §2.5; treehouse key and window)', () {
    final key = light('key', minD: 300, maxD: 300, wrap: 0.3);
    expect(key.falloff.minDistance, 256);
    expect(key.falloff.invDelta, closeTo(-256 / 300, 1e-6)); // −0.8533
    final win = light('win', minD: 1, maxD: 12, wrap: 0.7);
    expect(win.falloff.minDistance, closeTo(1 + 1 / 11, 1e-6)); // 1.091
    expect(win.falloff.invDelta, closeTo(-1 / 11, 1e-6)); // −0.0909
    expect(light('z', maxD: 0.005).falloff, (minDistance: 0.0, invDelta: 0.0));
    expect(win.wrapAround.a, closeTo(1 / 1.7, 1e-9));
    expect(win.wrapAround.b, closeTo(0.7 / 1.7, 1e-9));
  });

  test('final colour = lerp(dark, colour, dimmer) × intensity; a = colour '
      'correction (0x6bc670)', () {
    final l = light(
      'l',
      color: Vector4(1, 0.5, 0, 1),
      intensity: 2,
      dimmer: 0.75,
    );
    expect(l.finalColor.xyz, Vector3(1.5, 0.75, 0));
    expect(l.finalColor.w, 0);
    expect(
      l.selectionBrightness,
      closeTo((0.30 + 0.59 * 0.5) * 2 * 0.75, 1e-9),
    );
  });

  test('directional, shadow and point lights: buffer position', () {
    final d = light('d', type: 0)..direction = Vector3(0, 0, 1);
    expect(d.bufferPosition, Vector3(0, 0, 1000));
    expect(light('p', at: Vector3(1, 2, 3)).bufferPosition, Vector3(1, 2, 3));
  });

  test('points rank key lights first, then by weight; the previous slot 0 '
      'gets ×10; slots 1..3 sort by name (LRE §3.1–3.2)', () {
    final near = light('b_near', at: Vector3(1, 0, 0));
    final far = light('a_far', at: Vector3(6, 0, 0));
    final o = lightObject(
      lights: [far, near],
      center: Vector3.zero(),
      radius: 0,
      lightmapped: false,
    );
    expect(o.slots.map((s) => s.light.name), ['b_near', 'a_far']);
    final sticky = lightObject(
      lights: [far, near],
      center: Vector3.zero(),
      radius: 0,
      lightmapped: false,
      previousSlot0: far,
    );
    expect(sticky.slot0!.name, 'a_far');
    final keyed = lightObject(
      lights: [
        near,
        light('k', key: true, at: Vector3(9, 0, 0)),
      ],
      center: Vector3.zero(),
      radius: 0,
      lightmapped: false,
    );
    expect(keyed.slot0!.name, 'k');
  });

  test('the 4th slot fades as the 5th catches up; the rest fold into SH', () {
    final ls = [
      for (var i = 0; i < 5; i++)
        light('l$i', at: Vector3(1.0 + i * 0.01, 0, 0)),
    ];
    final o = lightObject(
      lights: ls,
      center: Vector3.zero(),
      radius: 0,
      lightmapped: false,
    );
    expect(o.slots, hasLength(4));
    expect(o.slots.last.fade, lessThan(1));
    expect(o.features & 4, 4); // VAR_SH: something was folded
    expect(o.sh[0].x, greaterThan(0));
  });

  test('a directional light folds with the exact constants (0x9f3070)', () {
    final d = light('d', type: 0, wrap: 0)..direction = Vector3(0, 1, 0);
    final o = lightObject(
      lights: [d],
      center: Vector3.zero(),
      radius: 0,
      lightmapped: false,
    );
    expect(o.slots, isEmpty);
    expect(o.sh[0].x, closeTo(4 / 17, 1e-6)); // c·4/17·(1 + w/2)
    expect(o.sh[1].x, closeTo(12 / 17 * (2 / 3), 1e-6)); // y term
    expect(o.sh[6].x, closeTo(5 / 17 * 0.25 * -1, 1e-6)); // 3z² − 1, z = 0
    expect(o.sh[8].x, closeTo(15 / 17 * 0.25 * -1, 1e-6)); // x² − y²
  });

  test('a lightmapped object lights only Dynamic-on-LightMap lights; the '
      'nearest local ambient adds to DC unless lightmapped', () {
    final amb1 = light(
      'amb1',
      type: 2,
      at: Vector3(5, 0, 0),
      color: Vector4(0.5, 0.5, 0.5, 1),
    );
    final amb2 = light(
      'amb2',
      type: 2,
      at: Vector3(1, 0, 0),
      color: Vector4(0.1, 0.2, 0.3, 1),
    );
    final torch = light('torch', dynamicOnLightmap: true, at: Vector3(1, 0, 0));
    final p = light('p', at: Vector3(1, 0, 0));
    final o = lightObject(
      lights: [amb1, amb2, torch, p],
      center: Vector3.zero(),
      radius: 0,
      lightmapped: true,
      sceneAmbient: Vector3(0.01, 0, 0),
    );
    // Both points take slots (0x6b8ee0 gathers the group); only the
    // Dynamic-on-LightMap one packs a colour (§2.5); nothing folds.
    final lit = {for (final s in o.slots) s.light.name: s.lit};
    expect(lit, {'torch': true, 'p': false});
    expect(o.sh[0], Vector3(0.01, 0, 0)); // amb2 skipped: lightmapped
    expect(o.features & 4, 0);
    final u = lightObject(
      lights: [amb1, amb2],
      center: Vector3.zero(),
      radius: 0,
      lightmapped: false,
    );
    expect(u.sh[0], Vector3(0.1, 0.2, 0.3));
  });

  test('no lights, or a light at the centre: finite numbers only (RF5)', () {
    final o = lightObject(
      lights: const [],
      center: Vector3.zero(),
      radius: 0,
      lightmapped: false,
    );
    expect(o.slots, isEmpty);
    expect(o.sh.every((c) => c.x == 0 && c.y == 0 && c.z == 0), isTrue);
    // Five lights at the centre: the 5th folds along normalize(0) → DC only.
    final at = lightObject(
      lights: [for (var i = 0; i < 5; i++) light('c$i', maxD: 1, minD: 0.5)],
      center: Vector3.zero(),
      radius: 1,
      lightmapped: false,
    );
    expect(at.slots, hasLength(4));
    for (final c in [...at.sh, at.shMin]) {
      expect([c.x, c.y, c.z].every((v) => v.isFinite), isTrue);
    }
  });

  test('mergeSphere: 0x999ff0 (empty, contained, grown)', () {
    final c = Vector3.zero();
    var r = mergeSphere(c, 0, Vector3(1, 2, 3), 4);
    expect((c, r), (Vector3(1, 2, 3), 4.0));
    // Inside (with the 1.0001 slack): unchanged.
    r = mergeSphere(c, r, Vector3(2, 2, 3), 3);
    expect((c, r), (Vector3(1, 2, 3), 4.0));
    // An empty sphere adds nothing; a larger one that holds it replaces it.
    r = mergeSphere(c, r, Vector3(100, 0, 0), 0);
    expect(r, 4.0);
    r = mergeSphere(c, r, Vector3(1, 2, 0), 20);
    expect((c, r), (Vector3(1, 2, 0), 20.0));
    // Disjoint: the smallest sphere through both far ends.
    final d = Vector3(0, 0, 0);
    final rd = mergeSphere(
      d,
      mergeSphere(d, 0, Vector3.zero(), 1),
      Vector3(10, 0, 0),
      1,
    );
    expect(d.x, closeTo(5, 1e-12));
    expect(rd, closeTo(6, 1e-12));
  });

  test('a Local Ambient Falloff light far from a large object adds nothing '
      '(TownFairDestroyed: the Wither colour suck and the town terrain)', () {
    // adv_townFairDestroyed_meshesJ's 12 sets merged in order (state sphere)
    // and light_char_witherstorm_colorsuck (type 8, −2, Min 16, Max 32) on
    // the Wither's root. The mean-of-centres sphere the port used before
    // ((−175.2, 3.6, 47.8), r 742.5) put the light inside it and darkened
    // the whole mesh by −1 (the bridge and streets black, the far hills a
    // flat fog-blue band).
    final suck = light(
      'suck',
      type: 8,
      minD: 16,
      maxD: 32,
      intensity: -2,
      color: Vector4(1, 0.956863, 0.352941, 1),
      at: Vector3(-119.65, 50.75, -0.5),
    );
    final merged = lightObject(
      lights: [suck],
      center: Vector3(-440.733, -0.686, 160.869),
      radius: 454.015,
      lightmapped: false,
    );
    expect(merged.sh[0], Vector3.zero());
    final mean = lightObject(
      lights: [suck],
      center: Vector3(-175.188, 3.608, 47.809),
      radius: 742.503,
      lightmapped: false,
    );
    expect(mean.sh[0].x, closeTo(-1, 1e-6));
  });

  test('Light Wrap Around keeps at least −0.99999899 (setter 0x6bce70): '
      'the Witherstorm body lights author −50', () {
    TtLight light(double w) => lightFromKeys(
      'l',
      (k) => k == 'Light Wrap Around' ? w : null,
    );
    expect(light(-50).wrap, closeTo(-0.99999899, 1e-8));
    expect(light(-0.5).wrap, -0.5);
    expect(light(2).wrap, 2);
  });
}
