@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// The Ep101 episode slice: `$MCSM_EP101_SLICE`, or its place on the drive.
final ep101 =
    Platform.environment['MCSM_EP101_SLICE'] ??
    mcsmPath('converted/s1/slices/ep101');

/// Agents' keys for the rules (every named agent exists, logic_game is the
/// Game Logic set).
class _Props implements PropertyAccess {
  final values = <String, Map<int, FlowProp>>{};
  void seed(String agent, String key, String type, Object? v) =>
      (values[agent.toLowerCase()] ??= {})[parseHex64(key)] = FlowProp(
        FlowSym(parseHex64(key)),
        type,
        v,
      );
  @override
  bool get hasGameLogic => true;
  @override
  bool hasAgent(String agent) => true;
  @override
  FlowProp? get(String? agent, int key) =>
      values[(agent ?? 'logic_game').toLowerCase()]?[key];
  @override
  void set(String? agent, FlowProp value) {}
}

/// "1 - Told Reuben to Run" (logic_game) and `Runtime: Visible`.
const _toldReuben = 'aa1d549e1dba68cc', _visible = '9c3c5c9dcb9e790e';

ChoreEngine _engine(_Props p) {
  final rules = RuleEngine(p);
  return ChoreEngine(SliceIndex(ep101))
    ..ruleTest = (m) => rules.test(FlowRule.fromMirror(m));
}

Iterable<ResourceBinding> _bindings(ChoreInst i) sync* {
  for (final b in i.bindings) {
    yield b;
    if (b.nested case final n?) yield* _bindings(n);
  }
}

/// Chore resources' and agents' enabled rules (AddResources 0x6ed1a0 at
/// 0x6ed262 → 0x853bb0/0x854b60 → 0x8459b0 → Rule::TestConditions
/// 0x845c40; false skips the resource, 0x6ed7bf).
void main() {
  final skip = File('$ep101/manifest.json').existsSync()
      ? false
      : 'no Ep101 slice at $ep101';

  // petraSavesJesseFromSpider: Reuben's property resource shows him and
  // attaches him to Jesse only while "1 - Told Reuben to Run" is false.
  test('petraArrives_1: told Reuben to run → no Reuben resource, no attach '
      'to Jesse; not told → he shows on Jesse', () {
    for (final told in [true, false]) {
      final p = _Props()..seed('logic_game', _toldReuben, 'bool', told);
      final e = _engine(p);
      e.play('env_wilderness_cs_petraArrives_1.chore');
      final gated = _bindings(
        e.playing.single,
      ).where((b) => b.resource.nameCrc == 'a4198bce8ef8f9ae');
      expect(gated, told ? isEmpty : isNotEmpty, reason: 'told $told');
      var onJesse = false, shown = false;
      for (var i = 0; i < 22 * 30; i++) {
        e.advance(1 / 30);
        final s = e.evaluate()['Reuben'];
        if (s == null) continue;
        final li = LocationInfo.parse(
          s.properties['Scene: Location Info'] ??
              s.transientProperties['Scene: Location Info'],
        );
        if (li?.agent == 'Jesse') onJesse = true;
        if (s.properties['Runtime: Visible'] == true) shown = true;
      }
      expect(onJesse, !told, reason: 'told $told');
      expect(shown, !told, reason: 'told $told');
    }
  }, skip: skip);

  // Mine ambience: NV_Reuben sound events on the mine's audio agent play
  // only while Reuben is visible.
  test('tunnelPassage_33: Reuben hidden → no NV_Reuben sound; shown → they '
      'fire', () {
    const gated = {'4c9736c375ae9af7', '8782e272c99bd181', 'b35d2458728c3ac0'};
    for (final visible in [false, true]) {
      final p = _Props()..seed('Reuben', _visible, 'bool', visible);
      final e = _engine(p);
      final started = <String>{};
      e.events.listen((ev) {
        if (ev is ResourceStarted && ev.kind == ResourceKind.soundEvent) {
          started.add(ev.nameCrc);
        }
      });
      final c = e.play('env_wildernessMine_cs_tunnelPassage_33.chore');
      var ended = false;
      c.onStopped.add(() => ended = true);
      for (var i = 0; i < 40 * 30 && !ended; i++) {
        e.advance(1 / 30);
        e.evaluate();
      }
      expect(
        started.intersection(gated),
        visible ? gated : isEmpty,
        reason: 'visible $visible',
      );
      // Ungated sounds play either way.
      expect(started.difference(gated), isNotEmpty);
    }
  }, skip: skip);
}
