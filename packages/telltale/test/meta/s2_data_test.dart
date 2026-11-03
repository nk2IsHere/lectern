import 'dart:convert';
import 'dart:typed_data';

import 'package:telltale/src/meta/types/s2_alternate_types.dart';
import 'package:telltale/src/meta/types/s2_versions.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

final s2 = MetaTypeRegistry.s2;

/// An MSV6 file whose class table holds [classes] (root first).
Uint8List msv6(List<(String, int)> classes, List<int> body) {
  final w = MetaWriter(s2)
    ..bytes(Uint8List.fromList('6VSM'.codeUnits))
    ..u32(body.length)
    ..u32(0)
    ..u32(0)
    ..u32(classes.length);
  for (final (name, version) in classes) {
    w
      ..u64(crc64OfName(name))
      ..u32(version);
  }
  return (w..bytes(Uint8List.fromList(body))).takeBytes();
}

List<int> u32(int v) => [v & 0xff, v >> 8 & 0xff, v >> 16 & 0xff, v >>> 24];
List<int> u64(int v) => [...u32(v & 0xffffffff), ...u32(v >>> 32)];

MetaFile roundTrip(Uint8List bytes, MetaTypeRegistry reg) {
  final f = MetaFile.parse(MemoryByteSource(bytes), reg);
  expect(f.toBytes(), bytes);
  return f;
}

// The MSV6 version-CRC rule (formats/telltale/archives.md "Version CRC").
final _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = c & 1 != 0 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
  }
  return c;
});

int _crc32(int crc, List<int> bytes) {
  var c = crc ^ 0xffffffff;
  for (final b in bytes) {
    c = _crcTable[(c ^ b) & 0xff] ^ (c >>> 8);
  }
  return c ^ 0xffffffff;
}

int versionCrc(MetaTypeRegistry reg, List<MemberDesc> members) {
  var c = _crc32(0, u32(0xffffffff));
  for (final m in members.where((m) => m.serialized)) {
    c = _crc32(c, utf8.encode(m.name));
    c = _crc32(c, u64(crc64OfName(m.type)));
    c = _crc32(c, [if (reg.isBlocked(m.type, m.flags)) 1 else 0]);
  }
  return c;
}

void main() {
  test('dialog system settings: group maps of both seasons round-trip', () {
    List<int> group(int uid, int cat, int handle) => [
      ...u32(8), ...u32(uid), // UID::Owner, blocked
      ...u32(cat), ...u32(2), // mGroupCat, mVer
      ...u32(12), ...u64(handle), // mhProps
    ];
    List<int> map(List<List<int>> groups) {
      final inner = [...u32(groups.length), for (final g in groups) ...g];
      return [...u32(inner.length + 4), ...inner];
    }

    final body = [
      ...map([group(1, 1002, 0x5656c32b333d4ae3), group(2, 1000, 7)]),
      ...map([group(5, 1000, 9)]),
    ];
    for (final reg in [MetaTypeRegistry.s1, s2]) {
      final bytes = msv6([
        ('DlgSystemSettings', reg.versionOf('DlgSystemSettings')!),
      ], body);
      final f = roundTrip(bytes, reg);
      final user = (f.root as MetaObject)['mPropsMapUser'] as MetaObject;
      expect((user.extra['groups'] as List).length, 2);
    }
  });

  test('language lookup map: the id range is stored inline', () {
    final set = [
      ...u32(0x1705d001), ...u32(0x1705dfff), // TRange<unsignedint>
      ...u32(8), ...u32(0), // mAdditionalIDs
      ...u32(12), ...u64(0xbac9c116ddd5549a), // mhDlg
    ];
    final body = [...u32(8 + set.length), ...u32(1), ...set];
    final f = roundTrip(
      msv6([('LanguageLookupMap', s2.versionOf('LanguageLookupMap')!)], body),
      s2,
    );
    final ids = ((f.root as MetaObject)['mIDSets'] as List).single;
    expect((ids as MetaObject)['mIDRange'], isA<MetaObject>());
  });

  test('an older class version reads and writes with its own layout', () {
    const page = 'T3LightSceneInternalData::LightmapPage';
    final old = [...u32(12), ...u64(0x1234), ...u32(5)];
    final f = roundTrip(msv6([(page, 0x98ae366a)], old), s2);
    expect((f.root as MetaObject)['mFlags'], 5);
    final current = [...u32(12), ...u64(0x1234)];
    final g = roundTrip(msv6([(page, s2.versionOf(page)!)], current), s2);
    expect((g.root as MetaObject).fields.keys, ['mhTextureAtlas']);
    expect(
      () =>
          MetaFile.parse(MemoryByteSource(msv6([(page, 0x1111)], current)), s2),
      throwsA(isA<TelltaleFormatError>()),
    );
  });

  test('a ParticleInverseKinematics stores no bytes', () {
    final r = MetaReader(Uint8List(0), s2);
    expect(r.read('ParticleInverseKinematics'), isA<MetaObject>());
    expect(r.pos, 0);
  });

  test('the version fixes and alternates follow the MSV6 version CRC', () {
    for (final MapEntry(key: type, value: crc) in s2VersionFixes.entries) {
      expect(versionCrc(s2, s2.membersOf(type)!), crc, reason: type);
    }
    for (final MapEntry(key: type, value: versions)
        in s2AlternateTypes.entries) {
      // The lightmap entry's layout comes from the bytes alone.
      if (type == 'MeshSceneLightmapData::Entry') continue;
      for (final MapEntry(key: crc, value: members) in versions.entries) {
        expect(versionCrc(s2, members), crc, reason: type);
      }
    }
    expect(
      versionCrc(s2, s2.membersOf('LanguageLookupMap::DlgIDSet')!),
      s2.versionOf('LanguageLookupMap::DlgIDSet'),
    );
  });
}
