import 'bank.dart';
import 'fmod_model.dart';

/// The buses that the events of [extra] feed and the mixer [host] lacks,
/// with the buses above them, from the first bank of [extra] with a mixer.
/// Each bus keeps its GUID, volume and effects, takes [host]'s channel
/// layout and carries its own path under `path`. The bus under that
/// mixer's master feeds [host]'s master instead, its volume raised by the
/// one master's volume and lowered by the other's. The events then sound at
/// the level of their own mixer, through [host]'s master.
List<Json> extraBuses(Json? host, List<EventBank> extra) {
  Map<String, Json> byGuid(Json? m) => {
    for (final b in ((m?['buses'] as List?) ?? const []).cast<Map>())
      b['guid'] as String: b.cast<String, Object?>(),
  };
  final to = byGuid(host);
  final from = byGuid(
    extra
        .where((b) => (b.mixer?['buses'] as List?)?.isNotEmpty ?? false)
        .firstOrNull
        ?.mixer,
  );
  final master = to.values.where((b) => b['kind'] == 'MBUS').firstOrNull;
  if (master == null || from.isEmpty) return const [];
  final feeds = <String, String?>{};
  for (final bank in extra) {
    for (final e in bank.jsonByPath.values) {
      final ibus = (e['inputBus'] as Map?)?.cast<String, Object?>();
      if (ibus?['output'] case final String out when !to.containsKey(out)) {
        feeds[out] = ibus!['outputPath'] as String?;
      }
    }
  }
  double volume(Json? b) => (b?['volume'] as num?)?.toDouble() ?? 0;
  final out = <String, Json>{};
  for (final MapEntry(key: start, value: first) in feeds.entries) {
    var path = first;
    for (var b = from[start]; b != null; b = from[b['output']]) {
      final guid = b['guid']! as String;
      if (to.containsKey(guid) || out.containsKey(guid)) break;
      final next = from[b['output']];
      if (next == null) break;
      final top = from[next['output']] == null;
      out[guid] = {
        ...b,
        if (top) 'output': master['guid'],
        if (top) 'volume': volume(b) + volume(next) - volume(master),
        'inputChannelLayout': master['inputChannelLayout'],
        'path': ?path,
      };
      path = b['outputPath'] as String?;
    }
  }
  return [...out.values];
}
