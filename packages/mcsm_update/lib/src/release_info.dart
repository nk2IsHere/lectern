// The signed `release.json` of a release, which names its version, its
// bundles with their sizes and SHA-256 and the migrations of the game
// folder that it runs.
import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import 'version.dart';

/// One bundle of a release for one target, such as `macos-universal`.
final class ReleaseAsset {
  const ReleaseAsset({
    required this.file,
    required this.size,
    required this.sha256,
    this.url,
  });

  /// The file's name in the release, such as `Lectern-0.4.0-macos.dmg`.
  final String file;
  final int size;

  /// The SHA-256 of the file in lower-case hex.
  final String sha256;

  /// The address of the download. Null for a release that is read from
  /// files.
  final String? url;

  static ReleaseAsset? fromJson(Object? j) {
    if (j is! Map) return null;
    final file = j['file'], size = j['size'], hash = j['sha256'];
    if (file is! String || size is! int || hash is! String) return null;
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) return null;
    // A name with a folder in it could write outside the download's folder.
    if (file.contains('/') || file.contains(r'\') || file.startsWith('.')) {
      return null;
    }
    final url = j['url'];
    return ReleaseAsset(
      file: file,
      size: size,
      sha256: hash,
      url: url is String ? url : null,
    );
  }

  Map<String, Object?> toJson() => {
    'file': file,
    'size': size,
    'sha256': sha256,
    'url': ?url,
  };
}

/// A release as its `release.json` describes it. [json] holds every key of
/// the file, the signature too.
final class ReleaseInfo {
  ReleaseInfo._(this.json, this.version, this.assets);

  final Map<String, Object?> json;
  final PlayerVersion version;
  final Map<String, ReleaseAsset> assets;

  /// The format of the game folder that this release writes.
  int get gameFormat => _int(json['gameFormat']);

  /// The release makes again the overlays of a format below this one.
  int get remakeBelow => _int(json['remakeBelow']);

  /// The migrations of the game folder's format, as `mcsm game migrations
  /// --json` lists them.
  List<Map<String, Object?>> get migrations => [
    for (final m in (json['migrations'] as List?) ?? const [])
      if (m is Map<String, Object?>) m,
  ];

  /// The address of the release's notes, or null.
  String? get notes =>
      json['notes'] is String ? json['notes']! as String : null;

  String? get date => json['date'] is String ? json['date']! as String : null;

  static int _int(Object? v) => v is int ? v : 0;

  /// Reads a `release.json` from [text] without a check of its signature.
  /// Throws a [FormatException] when a required key is missing.
  static ReleaseInfo parse(String text) {
    final j = jsonDecode(text);
    if (j is! Map<String, Object?>) {
      throw const FormatException('release.json is not a JSON object');
    }
    final version = PlayerVersion.tryParse('${j['version']}');
    if (version == null) {
      throw FormatException('release.json has no version: ${j['version']}');
    }
    final assets = <String, ReleaseAsset>{};
    final a = j['assets'];
    if (a is Map) {
      for (final MapEntry(:key, :value) in a.entries) {
        if (ReleaseAsset.fromJson(value) case final asset?) {
          assets['$key'] = asset;
        }
      }
    }
    return ReleaseInfo._(j, version, assets);
  }

  /// Reads [text] and checks its signature against [keys], the raw 32-byte
  /// Ed25519 public keys in base64. Returns null when no key verifies it or
  /// the file does not read.
  static Future<ReleaseInfo?> verified(String text, List<String> keys) async {
    final ReleaseInfo info;
    try {
      info = parse(text);
    } on FormatException {
      return null;
    }
    return await verifySignature(info.json, keys) ? info : null;
  }
}

/// Returns the bytes that the signature of [json] covers. They are the
/// object without its `signature` key as JSON in UTF-8, with the keys of
/// every object in code-unit order and no white space.
List<int> canonicalBytes(Map<String, Object?> json) {
  Object? sorted(Object? v) => switch (v) {
    final Map m => {
      for (final k in (m.keys.map((k) => '$k').toList()..sort()))
        k: sorted(m[k]),
    },
    final List l => [for (final e in l) sorted(e)],
    _ => v,
  };
  final body = {...json}..remove('signature');
  return utf8.encode(jsonEncode(sorted(body)));
}

/// Checks the `signature` of [json], an Ed25519 signature in base64 over
/// [canonicalBytes], against each key of [keys].
Future<bool> verifySignature(
  Map<String, Object?> json,
  List<String> keys,
) async {
  final s = json['signature'];
  if (s is! String) return false;
  final List<int> sig;
  try {
    sig = base64.decode(s);
  } on FormatException {
    return false;
  }
  if (sig.length != 64) return false;
  final message = canonicalBytes(json);
  final ed = Ed25519();
  for (final k in keys) {
    final List<int> pub;
    try {
      pub = base64.decode(k);
    } on FormatException {
      continue;
    }
    if (pub.length != 32) continue;
    final ok = await ed.verify(
      message,
      signature: Signature(
        sig,
        publicKey: SimplePublicKey(pub, type: KeyPairType.ed25519),
      ),
    );
    if (ok) return true;
  }
  return false;
}

/// Signs [json] with the Ed25519 private key whose 32-byte seed is [seed]
/// in base64. Returns the object with its `signature` key set.
Future<Map<String, Object?>> signRelease(
  Map<String, Object?> json,
  String seed,
) async {
  final pair = await Ed25519().newKeyPairFromSeed(base64.decode(seed));
  final sig = await Ed25519().sign(canonicalBytes(json), keyPair: pair);
  return {...json}..['signature'] = base64.encode(sig.bytes);
}

/// The public key of the private key whose seed is [seed], both in base64.
Future<String> publicKeyOf(String seed) async {
  final pair = await Ed25519().newKeyPairFromSeed(base64.decode(seed));
  final pub = await pair.extractPublicKey();
  return base64.encode(pub.bytes);
}

/// Makes a new Ed25519 key pair. Returns its seed and its public key, both
/// in base64.
Future<({String seed, String public})> newReleaseKey() async {
  final pair = await Ed25519().newKeyPair();
  final seed = await pair.extractPrivateKeyBytes();
  final pub = await pair.extractPublicKey();
  return (seed: base64.encode(seed), public: base64.encode(pub.bytes));
}
