/// Writes a copy of a bank with some record fields changed, for oracle tests
/// that need an event FMOD 1.06 would play differently (a polyphony limit, a
/// fixed modulator draw). The rebuild is byte-exact, so only the named
/// fields change.
///
/// usage: dart run tool/patch_bank.dart <in.bank> <out.bank> <edit>...
///   edit: <guid>.<field>=<value>  sets <field> in the item whose first
///         record has that guid (an EVTB, an instrument's body and its INST,
///         a MODB, …); the first record of the item that has the field wins.
///         <guid>.<field>[<n>].<sub>=<value> sets a field of a list entry;
///         <owner guid>#<property index>.<field>=<value> sets a field of the
///         modulator (MODU/MODB) on that property of that owner.
library;

import 'dart:io';

import 'package:fmod_bank/fmod_bank.dart';

void main(List<String> args) {
  if (args.length < 3) {
    stderr.writeln('usage: patch_bank.dart <in> <out> <guid>.<field>=<value>…');
    exit(64);
  }
  final model = BankModel.parse(File(args[0]).readAsBytesSync());
  for (final edit in args.skip(2)) {
    final eq = edit.indexOf('=');
    final dot = edit.indexOf('.');
    final guid = edit.substring(0, dot);
    final field = edit.substring(dot + 1, eq);
    final raw = edit.substring(eq + 1);
    final Object value = int.tryParse(raw) ?? double.parse(raw);
    if (!_apply(model.project, guid, field, value)) {
      stderr.writeln('no record for $edit');
      exit(1);
    }
  }
  File(args[1]).writeAsBytesSync(model.toBytes());
}

bool _apply(BankNode n, String guid, String field, Object value) {
  if (n is! BankList) return false;
  final recs = [
    for (final c in n.children)
      if (c is BankRecord) c.record,
  ];
  if (recs.isNotEmpty && _guidOf(recs.first) == guid) {
    for (final r in recs) {
      if (_set(r, field, value)) return true;
    }
  }
  for (final c in n.children) {
    // A bare record in a collection (a modulator at 0x3F).
    if (c is BankRecord && _guidOf(c.record) == guid) {
      if (_set(c.record, field, value)) return true;
    }
    if (_apply(c, guid, field, value)) return true;
  }
  return false;
}

Object? _guidOf(Map<String, Object?> r) {
  // A modulator: MODU (0x3F) or MODB (later), by its owner and property.
  final head = r[''] as Map? ?? r;
  if (head.containsKey('owner') && head.containsKey('propertyIndex')) {
    return '${head['owner']}#${head['propertyIndex']}';
  }
  return r['guid'] ?? head['guid'];
}

/// Sets [path] (`a`, `a[2].b`) in [r], looking through unnamed groups.
bool _set(Map<String, Object?> r, String path, Object value) {
  final m = RegExp(r'^([^.\[]+)(?:\[(\d+)\])?(?:\.(.+))?$').firstMatch(path)!;
  final key = m[1]!;
  if (!r.containsKey(key)) {
    for (final v in r.values) {
      if (v is Map<String, Object?> && _set(v, path, value)) return true;
    }
    return false;
  }
  if (m[2] == null) {
    final old = r[key];
    r[key] = old is double ? (value as num).toDouble() : value;
    return true;
  }
  final entry = (r[key] as List)[int.parse(m[2]!)] as Map<String, Object?>;
  return _set(entry, m[3]!, value);
}
