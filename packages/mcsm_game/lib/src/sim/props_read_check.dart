// A check of the property store's reads in place on every view, also on the
// build isolate. With MCSM_PROPS_READ_CHECK=<n> the sim sends with every
// n-th frame a hash of each named set's parents and of each own key's value
// as the game holds them at the publish. A view that applies the frame
// reads the same from the frame that it bound and writes each difference
// to the file MCSM_PROPS_READ_CHECK_LOG, else to stderr.
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_runtime/mcsm_runtime.dart';

/// Every how many frames the sim sends the hashes, 0 for never.
final propsReadCheckEvery =
    int.tryParse(Platform.environment['MCSM_PROPS_READ_CHECK'] ?? '') ?? 0;

// alloc-cold: a check, on with MCSM_PROPS_READ_CHECK
/// Per set store key, the hash of its parents' store keys, its deep version
/// and then pairs of each own key's crc64 and the hash of its value's text,
/// in the game.
Map<String, Int64List> propsReadHashes(PropertyStore store) {
  final out = <String, Int64List>{};
  for (final s in store.sets) {
    final key = s.storeKey;
    if (key == null) continue;
    final keys = s.ownKeys.toList();
    final h = Int64List(2 + 2 * keys.length);
    h[0] = '${[for (final p in s.parents) p.storeKey ?? p.name]}'.hashCode;
    h[1] = s.deepVersion;
    for (var i = 0; i < keys.length; i++) {
      h[2 + 2 * i] = keys[i];
      h[3 + 2 * i] = '${s.own(keys[i])}'.hashCode;
    }
    out[key] = h;
  }
  return out;
}

int _checked = 0, _differed = 0;

/// Compares [hashes] of [frame] with what [reader] reads in place and writes
/// the differences, at most 40 a frame. [where] names the view.
// alloc-cold: a check, on with MCSM_PROPS_READ_CHECK
void checkPropsReads(
  PropsReader reader,
  Map<String, Int64List> hashes,
  int frame,
  String where,
) {
  final out = StringBuffer();
  var lines = 0;
  void note(String line) {
    _differed++;
    if (lines++ < 40) out.writeln('$where frame $frame: $line');
  }

  final bound = reader.reader?.frame;
  hashes.forEach((key, h) {
    _checked++;
    final e = reader.setOf(key);
    if (e < 0 || !reader.live(e)) {
      note('no set $key in the bound frame $bound');
      return;
    }
    final parents =
        '${[for (final p in reader.parentsOf(e)) reader.keyOf[p] ?? reader.nameOf[p]]}';
    if (parents.hashCode != h[0]) note('$key parents $parents');
    final deep = reader.deepVersion(e);
    if (deep != h[1]) {
      note('$key deep version $deep in place, ${h[1]} in the game');
    }
    final own = reader.ownKeysOf(e);
    if (own.length * 2 + 2 != h.length) {
      note(
        '$key has ${own.length} own keys in place, ${(h.length - 2) ~/ 2} in the game',
      );
    }
    for (var i = 2; i + 1 < h.length; i += 2) {
      final crc = h[i];
      final v = '${reader.ownPropValue(e, crc)}';
      if (v.hashCode != h[i + 1]) {
        note(
          '$key ${crc.toRadixString(16)}: $v in place (bound frame $bound, '
          '${reader.missed} missed)',
        );
      }
    }
  });
  final text =
      '$where frame $frame: checked ${hashes.length} sets, '
      '$_differed differences in $_checked sets so far\n$out';
  final path = Platform.environment['MCSM_PROPS_READ_CHECK_LOG'];
  if (path == null) {
    stderr.write(text);
  } else {
    File(path).writeAsStringSync(text, mode: FileMode.append, flush: true);
  }
}
