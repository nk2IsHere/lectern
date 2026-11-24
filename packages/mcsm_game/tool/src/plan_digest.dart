// The digest of a frame plan that route_plan prints with --digests, for
// both seasons' builders: a change that keeps plans byte-identical is
// checked at many times of one replay.
import 'dart:convert';

import 'package:mcsm_look/mcsm_look.dart' show planFormat;
import 'package:prismarine_frame/prismarine_frame.dart';

/// [plan]'s digest (FNV-1a, 64 bits) over what `--out` writes: its JSON
/// with the blobs' bytes in their order.
String planDigest(FramePlan plan) {
  var h = 0xcbf29ce484222325;
  void add(List<int> bytes) {
    for (final b in bytes) {
      h = (h ^ b) * 0x100000001b3;
    }
  }

  var n = 0;
  final json = jsonEncode(
    planToJson(plan, (b) {
      add(b);
      return 'b${n++}';
    }, format: planFormat),
  );
  add(utf8.encode(json));
  return h.toUnsigned(64).toRadixString(16).padLeft(16, '0');
}
