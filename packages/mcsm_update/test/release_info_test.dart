import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:mcsm_update/mcsm_update.dart';
import 'package:test/test.dart';

import 'support.dart';

List<int> _hex(String h) => [
  for (var i = 0; i < h.length; i += 2)
    int.parse(h.substring(i, i + 2), radix: 16),
];

void main() {
  test('Ed25519 signs RFC 8032 test 1 as the RFC does', () async {
    final pair = await Ed25519().newKeyPairFromSeed(
      _hex('9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60'),
    );
    final pub = await pair.extractPublicKey();
    expect(
      pub.bytes,
      _hex('d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a'),
    );
    final sig = await Ed25519().sign(const [], keyPair: pair);
    expect(
      sig.bytes,
      _hex(
        'e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e06522490155'
        '5fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b',
      ),
    );
  });

  test('a good file verifies with the test key', () async {
    final pub = await publicKeyOf(testSeed);
    final info = await ReleaseInfo.verified(await signedRelease('0.2.0'), [
      pub,
    ]);
    expect(info, isNotNull);
    expect(info!.version, const PlayerVersion(0, 2, 0));
    expect(info.gameFormat, 1);
    expect(info.migrations.single['kind'], 'mark');
    expect(info.assets['linux-x64']!.size, 3);
  });

  test('a changed byte fails', () async {
    final pub = await publicKeyOf(testSeed);
    final text = await signedRelease('0.2.0');
    final changed = text.replaceFirst('"size":3', '"size":4');
    expect(changed, isNot(text));
    expect(await ReleaseInfo.verified(changed, [pub]), isNull);
    final bumped = text.replaceFirst('0.2.0', '0.3.0');
    expect(await ReleaseInfo.verified(bumped, [pub]), isNull);
  });

  test('a wrong key fails and a list with the right key passes', () async {
    final text = await signedRelease('0.2.0');
    final other = await newReleaseKey();
    expect(await ReleaseInfo.verified(text, [other.public]), isNull);
    expect(await ReleaseInfo.verified(text, releaseKeys), isNull);
    final pub = await publicKeyOf(testSeed);
    expect(await ReleaseInfo.verified(text, [other.public, pub]), isNotNull);
  });

  test('a file without a signature or with a bad one fails', () async {
    final pub = await publicKeyOf(testSeed);
    final j = jsonDecode(await signedRelease('0.2.0')) as Map<String, Object?>;
    expect(
      await ReleaseInfo.verified(jsonEncode({...j}..remove('signature')), [
        pub,
      ]),
      isNull,
    );
    expect(
      await ReleaseInfo.verified(jsonEncode({...j, 'signature': 'AAAA'}), [
        pub,
      ]),
      isNull,
    );
    expect(await ReleaseInfo.verified('not json', [pub]), isNull);
  });

  test('the signature covers the canonical form, not the key order', () async {
    final pub = await publicKeyOf(testSeed);
    final j = jsonDecode(await signedRelease('0.2.0')) as Map<String, Object?>;
    final reordered = {for (final k in j.keys.toList().reversed) k: j[k]};
    expect(
      await ReleaseInfo.verified(
        const JsonEncoder.withIndent('  ').convert(reordered),
        [pub],
      ),
      isNotNull,
    );
  });

  test('an asset whose name holds a folder is left out', () {
    final info = ReleaseInfo.parse(
      jsonEncode({
        'version': '0.2.0',
        'assets': {
          'linux-x64': {'file': '../x', 'size': 1, 'sha256': '0' * 64},
        },
      }),
    );
    expect(info.assets, isEmpty);
  });

  test('versions compare by their numbers', () {
    PlayerVersion v(String s) => PlayerVersion.tryParse(s)!;
    expect(v('0.10.0') > v('0.9.9'), isTrue);
    expect(v('1.0.0') > v('0.99.99'), isTrue);
    expect(v('0.1.0') == v('0.1.0'), isTrue);
    expect(PlayerVersion.tryParse('0.1'), isNull);
    expect(PlayerVersion.tryParse('v0.1.0'), isNull);
  });
}
