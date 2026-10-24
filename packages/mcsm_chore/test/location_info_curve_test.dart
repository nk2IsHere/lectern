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

  test('an attachment change steps; outside the keys it holds', () {
    final v = c.locationAt(0.5)! as Map;
    expect(v['mAttachmentAgent'], 'Lukas');
    expect(trans(c.locationAt(3))[0], 2);
  });
}
