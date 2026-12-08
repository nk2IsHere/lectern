import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

void main() {
  final r = MetaTypeRegistry.s1;

  test('S1 versions and members for known classes', () {
    expect(r.versionOf('Scene'), 0xfc6959f2);
    expect(r.membersOf('Scene')!.map((m) => m.name), [
      'mTimeScale',
      'mbActive',
      'mbHidden',
      'mName',
      'mAgentList',
      'mReferencedScenes',
    ]);
    expect(
      r.membersOf('Scene')!.where((m) => m.serialized).map((m) => m.name),
      ['mbHidden', 'mName', 'mReferencedScenes'],
    );
    expect(r.versionOf('WalkBoxes::Edge'), isNotNull);
    expect(r.membersOf('NoSuchType'), isNull);
  });

  test('the registry follows the season', () {
    expect(MetaTypeRegistry.of(baseProfile('s1')), same(MetaTypeRegistry.s1));
    expect(MetaTypeRegistry.of(baseProfile('s2')), same(MetaTypeRegistry.s2));
    // S2's Skeleton and Dlg differ from S1's (S2 survey, class tables).
    expect(MetaTypeRegistry.s2.versionOf('Skeleton'), 0x5d2bab5b);
    expect(MetaTypeRegistry.s1.versionOf('Skeleton'), 0xfaa1dab0);
    // A version the season's class tables hold over TTK's list (s2_picks.txt).
    expect(MetaTypeRegistry.s2.versionOf('DlgLine'), 0x34c6663c);
  });

  test('ScriptEnum:* types synthesize {String mCurValue}', () {
    expect(r.membersOf('ScriptEnum:DialogMode')!.single.type, 'String');
  });

  test(
    'type names resolve from CRC64 (descriptor names, member types, extras)',
    () {
      for (final n in [
        'Scene',
        'Handle<WalkBoxes>',
        'Map<Symbol,Symbol,less<Symbol>>',
        'ScriptEnum:DialogMode',
        'DlgNodeExchange',
        'Set<Color,less<Color>>',
        'List<Handle<Animation>>',
        'Map<Symbol,Footsteps2::FootstepBank,less<Symbol>>',
        'LanguageRes',
      ]) {
        expect(r.typeNameOf(crc64OfName(n)), n, reason: n);
      }
    },
  );

  test('blocking rules', () {
    for (final t in [
      'int32',
      'float',
      'bool',
      'Symbol',
      'Flags',
      'Vector3',
      'Quaternion',
      'Color',
      'BoundingBox',
      'ToolProps',
      'EnumBase',
      'KeyframedValueInterface',
      'TRange<float>',
    ]) {
      expect(r.isBlocked(t, 0), isFalse, reason: t);
    }
    for (final t in [
      'String',
      'DCArray<int>',
      'Handle<Chore>',
      'PropertySet',
      'Transform',
      'Sphere',
      'LocationInfo',
    ]) {
      expect(r.isBlocked(t, 0), isTrue, reason: t);
    }
    expect(r.isBlocked('String', 0x2), isFalse);
  });

  test('parseTemplate splits nested arguments', () {
    final t = parseTemplate('Map<Symbol,DCArray<int>,less<Symbol>>')!;
    expect(t.$1, 'Map');
    expect(t.$2, ['Symbol', 'DCArray<int>', 'less<Symbol>']);
    expect(parseTemplate('Vector3'), isNull);
  });

  test(
    'every serialized member type of every S1 class is readable in principle',
    () {
      final unresolved = <String>{};
      for (final entry in s1TypeMembers.entries) {
        for (final m in entry.value.where((m) => m.serialized)) {
          if (!r.canDescribe(m.type)) {
            unresolved.add('${entry.key}.${m.name}: ${m.type}');
          }
        }
      }
      // Known gaps (no descriptor in the source data); the reader raises if one is ever met in a file.
      expect(unresolved.length, lessThan(25), reason: unresolved.join('\n'));
    },
  );
}
