// The digests of a frame plan: the whole plan's, which route_plan prints
// with --digests, and one for each part of it, which find the first part of
// two plans that differs.
import 'dart:convert';

import 'package:prismarine_frame/prismarine_frame.dart';

import 'plan_format.dart';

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
  return _hex(h);
}

/// The digest of each part of [plan]: each entry of its JSON's top level,
/// and of each list or map there each element, with each blob in its place
/// as its bytes' digest. A part's name is its path, such as `passes/3`.
Map<String, String> planPartDigests(FramePlan plan) {
  final json = planToJson(
    plan,
    (b) => 'blob ${_hex(_fnv(b))}',
    format: planFormat,
  );
  final out = <String, String>{};
  String digest(Object? v) => _hex(_fnv(utf8.encode(jsonEncode(v))));
  json.forEach((key, value) {
    out[key] = digest(value);
    if (value is List) {
      for (var i = 0; i < value.length; i++) {
        out['$key/$i'] = digest(value[i]);
      }
    } else if (value is Map) {
      value.forEach((k, v) => out['$key/$k'] = digest(v));
    }
  });
  return out;
}

int _fnv(List<int> bytes) {
  var h = 0xcbf29ce484222325;
  for (final b in bytes) {
    h = (h ^ b) * 0x100000001b3;
  }
  return h;
}

String _hex(int h) => h.toUnsigned(64).toRadixString(16).padLeft(16, '0');
