import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';

Map<String, Object?> _li(
  String agent,
  String node,
  List<double> q,
  List<double> t,
) => {
  r'$type': 'LocationInfo',
  'mAttachmentAgent': agent,
  'mAttachmentNode': {r'$sym': node},
  'mInitialLocalTransform': {r'$type': 'Transform', 'mRot': q, 'mTrans': t},
};

void main() {
  // KeyframedValue<LocationInfo> (Ep102 ForestTile cs_Enter_60's bow): the
  // local transform interpolates between keys on one attachment and steps
  // across an attachment change (harness 2026-10-24).
  final c = Control(
    'Scene: Location Info',
    'LocationInfo',
    Curve([
      Key(0, _li('Lukas', 'aaaaaaaaaaaaaaaa', [0, 0, 0, 1], [0, 0, 0]), 2),
      Key(1, _li('Jesse', 'bbbbbbbbbbbbbbbb', [0, 0, 0, 1], [0, 0, 0]), 2),
      Key(2, _li('Jesse', 'bbbbbbbbbbbbbbbb', [0, 0, 0, 1], [2, 0, 0]), 2),
    ]),
  );
  List<double> trans(Object? v) =>
      ((v! as Map)['mInitialLocalTransform'] as Map)['mTrans'] as List<double>;

  test('same attachment: the local transform interpolates', () {
    final v = c.locationAt(1.5)! as Map;
    expect(v['mAttachmentAgent'], 'Jesse');
    expect(trans(v)[0], closeTo(1, 1e-6));
  });

  test('a key gap of at most 1e-4 s holds the earlier key (0x5bce40: the '
      'key\'s 1/(next - time) is 0): getOnHorse_20\'s 0.0999 ms fade', () {
    final f = Curve<double>([
      const Key(0, 0.0, 2),
      const Key(0.0001, 1.0, 4),
      const Key(2.2708065509796143, 1.0, 4),
      const Key(2.270906448364258, 0.0, 2),
    ]);
    expect(f.evalFloat(2.27085), 1.0);
    expect(f.evalFloat(2.2709064483642578), 0.0);
    // A gap just over 1e-4 interpolates.
    final g = Curve<double>([const Key(0, 1.0, 2), const Key(0.0002, 0.0, 2)]);
    expect(g.evalFloat(0.0001), closeTo(0.5, 1e-6));
  });

  test('an attachment change steps; outside the keys it holds', () {
    final v = c.locationAt(0.5)! as Map;
    expect(v['mAttachmentAgent'], 'Lukas');
    expect(trans(c.locationAt(3))[0], 2);
  });
}
