// Compares agents' world transforms in two state dumps: the harness's
// `state` output (exe) and the player's F12 state.json (port).
//
//   dart tools/oracle/harness_compare.dart <exe-state.json> <player-state.json> [name-regexp]
//
// Prints, per agent present in both, the position difference (metres) and the
// rotation difference (degrees, sign-agnostic), largest first.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

Map<String, Map<String, dynamic>> agents(Object? state) {
  final m = <String, Map<String, dynamic>>{};
  final list = (state as Map)['agents'] as List? ?? const [];
  for (final a in list.cast<Map>()) {
    final name = a['name'];
    if (name is String && !m.containsKey(name)) {
      m[name] = a.cast<String, dynamic>();
    }
  }
  return m;
}

List<double>? vec(Object? v) =>
    v is List ? v.map((e) => (e as num).toDouble()).toList() : null;

void main(List<String> args) {
  if (args.length < 2) {
    stderr.writeln(
      'usage: harness_compare.dart <exe-state.json> <player-state.json> [name-regexp]',
    );
    exit(2);
  }
  Object? load(String p) {
    final v = jsonDecode(File(p).readAsStringSync());
    // A harness `lua`/`h` reply may be wrapped in a list.
    return v is List && v.length == 1 ? v.first : v;
  }

  final exe = agents(load(args[0]));
  final port = agents(load(args[1]));
  final re = args.length > 2 ? RegExp(args[2]) : null;
  final rows = <(double, String)>[];
  for (final name in exe.keys) {
    if (re != null && !re.hasMatch(name)) continue;
    final p = port[name];
    if (p == null) continue;
    final ep = vec(exe[name]!['position']), pp = vec(p['position']);
    final eq = vec(exe[name]!['rotation']), pq = vec(p['rotation']);
    if (ep == null || pp == null) continue;
    final dp = sqrt(
      List.generate(3, (i) => pow(ep[i] - pp[i], 2)).reduce((a, b) => a + b),
    );
    var da = double.nan;
    if (eq != null && pq != null) {
      // Normalised first: the player's dump rounds to 4 decimals.
      double norm(List<double> q) =>
          sqrt(q.map((x) => x * x).reduce((a, b) => a + b));
      final ne = norm(eq), np = norm(pq);
      final dot =
          (List.generate(4, (i) => eq[i] * pq[i]).reduce((a, b) => a + b) /
                  (ne * np))
              .abs()
              .clamp(0.0, 1.0);
      da = 2 * acos(dot) * 180 / pi;
    }
    String f(List<double> v) => v.map((x) => x.toStringAsFixed(4)).join(', ');
    rows.add((
      dp,
      '${name.padRight(28)} dpos ${dp.toStringAsFixed(4)} m  drot ${da.toStringAsFixed(2)}°  exe (${f(ep)})  port (${f(pp)})',
    ));
  }
  rows.sort((a, b) => b.$1.compareTo(a.$1));
  for (final r in rows) {
    print(r.$2);
  }
  print('${rows.length} agents compared');
}
