// The digest of a frame plan that route_plan prints with --digests, for
// both seasons' builders: a change that keeps plans byte-identical is
// checked at many times of one replay.
import 'dart:convert';

import 'package:mcsm_look/mcsm_look.dart' show planFormat;
import 'package:prismarine_frame/prismarine_frame.dart';

const _start = 0xcbf29ce484222325;

int _add(int h, List<int> bytes) {
  for (final b in bytes) {
    h = (h ^ b) * 0x100000001b3;
  }
  return h;
}

// An int of 64 bits has a sign, which toUnsigned(64) keeps.
String _text(int h) => [
  for (final half in [h >>> 32, h & 0xffffffff])
    half.toRadixString(16).padLeft(8, '0'),
].join();

/// [plan]'s digest (FNV-1a, 64 bits) over what `--out` writes: its JSON
/// with the blobs' bytes in their order.
String planDigest(FramePlan plan) {
  var h = _start, n = 0;
  final json = jsonEncode(
    planToJson(plan, (b) {
      h = _add(h, b);
      return 'b${n++}';
    }, format: planFormat),
  );
  return _text(_add(h, utf8.encode(json)));
}

/// [plan]'s JSON over lines, with the digest of each blob in its place.
String planText(FramePlan plan) => const JsonEncoder.withIndent(' ').convert(
  planToJson(
    plan,
    (b) => '${b.length} bytes ${_text(_add(_start, b))}',
    format: planFormat,
  ),
);
