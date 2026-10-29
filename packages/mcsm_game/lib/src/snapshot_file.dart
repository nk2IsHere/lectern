// Game-state snapshots on disk (spec 2026-10-29-state-snapshots, R2–R3):
// `runs/<stamp>/snapshots/<frames>.snap` holds one JSON header line, then the
// zlib-compressed body ([GameSessionSnapshots.writeSnapshot]). A snapshot
// belongs to a route when the hash of the route's header and first frames
// matches its header's ([routeLineHash]); a replay loads the latest one at
// or before its target and plays the route from there.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'recording.dart';
import 'session.dart';
import 'snapshot.dart';

/// The snapshot format a header names (with [gameSnapshotVersion]).
const snapshotFileFormat = 'mcsm.snapshot/1';

/// One snapshot file and its header.
class GameSnapshot {
  GameSnapshot(this.path, this.header);

  final String path;
  final Map<String, Object?> header;

  /// The route frames played before it (it was taken after that many).
  int get frames => (header['frames']! as num).toInt();

  /// The game time and the session's frame count then.
  double get time => (header['time']! as num).toDouble();

  /// The hash of the route's header and first [frames] frame lines.
  int get routeHash => _parseHash(header['routeHash']! as String);

  /// Event-log lines before the snapshot, and those of them that aren't
  /// real-time-only ([realTimeLogLines]): a replay from it compares a run's
  /// log from there.
  int get logLines => (header['logLines']! as num).toInt();
  int get logKept => (header['logKept']! as num).toInt();

  /// The body (decompressed).
  Uint8List body() {
    final bytes = File(path).readAsBytesSync();
    final nl = bytes.indexOf(10);
    return Uint8List.fromList(zlib.decode(Uint8List.sublistView(bytes, nl + 1)));
  }

  /// The header of the snapshot at [path] (its first line), or null when it
  /// isn't one.
  static GameSnapshot? open(String path) {
    try {
      final f = File(path).openSync();
      try {
        final head = <int>[];
        while (head.length < 1 << 16) {
          final b = f.readByteSync();
          if (b < 0 || b == 10) break;
          head.add(b);
        }
        final h = jsonDecode(utf8.decode(head));
        if (h is! Map || h['format'] != snapshotFileFormat) return null;
        if (h['version'] != gameSnapshotVersion) return null;
        return GameSnapshot(path, h.cast<String, Object?>());
      } finally {
        f.closeSync();
      }
    } on Object {
      return null;
    }
  }

  /// The snapshots in [dir], oldest first.
  static List<GameSnapshot> list(String dir) {
    final d = Directory(dir);
    if (!d.existsSync()) return const [];
    final out = [
      for (final f in d.listSync().whereType<File>())
        if (f.path.endsWith('.snap')) ?open(f.path),
    ]..sort((a, b) => a.frames.compareTo(b.frames));
    return out;
  }

  /// The snapshot directories a route's own location suggests: its run's
  /// (`<run>/route.jsonl`, `<run>/dumps/<n>/route.jsonl`,
  /// `<run>/saves/<n>/route.jsonl`).
  static List<String> dirsFor(String routePath) {
    final dir = File(routePath).absolute.parent;
    return [
      '${dir.path}/snapshots',
      if (dir.parent.uri.pathSegments.reversed.skip(1).firstOrNull
          case 'dumps' || 'saves')
        '${dir.parent.parent.path}/snapshots',
    ];
  }

  /// The latest snapshot of [route] taken at or before frame [frames] (the
  /// route frames to play), from [dirs] (default: [dirsFor] the route's
  /// file); null when there is none.
  static GameSnapshot? latestFor(
    InputReplay route, {
    required int frames,
    List<String>? dirs,
  }) {
    final where = dirs ?? (route.path == null ? const <String>[] : dirsFor(route.path!));
    GameSnapshot? best;
    for (final dir in where) {
      for (final s in list(dir)) {
        if (s.frames > frames || s.frames > route.length) continue;
        if (route.hashAt(s.frames) != s.routeHash) continue;
        if (best == null || s.frames > best.frames) best = s;
      }
    }
    return best;
  }

  /// The latest snapshot of [route] at or before game time [time] (the
  /// header's time).
  static GameSnapshot? latestBeforeTime(
    InputReplay route, {
    required double time,
    List<String>? dirs,
  }) {
    final where = dirs ?? (route.path == null ? const <String>[] : dirsFor(route.path!));
    GameSnapshot? best;
    for (final dir in where) {
      for (final s in list(dir)) {
        if (s.time > time || s.frames > route.length) continue;
        if (route.hashAt(s.frames) != s.routeHash) continue;
        if (best == null || s.frames > best.frames) best = s;
      }
    }
    return best;
  }
}

// 64-bit hashes as 16 hex digits (two 32-bit halves: a negative int has no
// unsigned 64-bit form on the VM).
String snapshotHashText(int h) =>
    '${((h >> 32) & 0xffffffff).toRadixString(16).padLeft(8, '0')}'
    '${(h & 0xffffffff).toRadixString(16).padLeft(8, '0')}';

int _parseHash(String s) =>
    (int.parse(s.substring(0, 8), radix: 16) << 32) |
    int.parse(s.substring(8), radix: 16);

/// The header of a snapshot of [g] taken after [frames] route frames whose
/// hash is [routeHash]; [writeMs] and [bytes] are recorded for the record.
Map<String, Object?> snapshotHeader(
  GameSession g, {
  required int frames,
  required int routeHash,
  required int bodyBytes,
  required double writeMs,
  String? reason,
}) => {
  'format': snapshotFileFormat,
  'version': gameSnapshotVersion,
  'frames': frames,
  'time': g.runtime.time,
  'frame': g.frame,
  'routeHash': snapshotHashText(routeHash),
  'logLines': eventLogCounts(g.runtime.log).$1,
  'logKept': eventLogCounts(g.runtime.log).$2,
  'scene': g.scenes.bottomScene?.name,
  'bodyBytes': bodyBytes,
  'writeMs': (writeMs * 100).round() / 100,
  'reason': ?reason,
};

/// [path]'s file bytes: the header line, then [body] compressed.
Uint8List snapshotFileBytes(Map<String, Object?> header, Uint8List body) {
  final head = utf8.encode('${jsonEncode(header)}\n');
  final z = ZLibCodec(level: 6).encode(body);
  return Uint8List(head.length + z.length)
    ..setAll(0, head)
    ..setAll(head.length, z);
}

/// Writes a snapshot file (temp file, then rename: a reader never sees a
/// half-written one).
void writeSnapshotFileSync(
  String path,
  Map<String, Object?> header,
  Uint8List body,
) {
  final f = File(path)..parent.createSync(recursive: true);
  final tmp = File('$path.tmp')..writeAsBytesSync(snapshotFileBytes(header, body));
  tmp.renameSync(f.path);
}

/// [writeSnapshotFileSync] on a worker isolate (compression and the write
/// off the calling isolate's frame), then [pruneSnapshots] of its directory
/// at game time [pruneAt] when given. Returns the compressed file's size.
Future<int> writeSnapshotFile(
  String path,
  Map<String, Object?> header,
  Uint8List body, {
  double? pruneAt,
}) {
  final data = TransferableTypedData.fromList([body]);
  return Isolate.run(() {
    writeSnapshotFileSync(path, header, data.materialize().asUint8List());
    if (pruneAt != null) pruneSnapshots(File(path).parent.path, now: pruneAt);
    return File(path).lengthSync();
  }, debugName: 'mcsm snapshot write');
}

/// When a playing session takes its snapshots (spec R2): at the first frame
/// after a scene open (at most one per [sceneGap] seconds of game time), and
/// every [every] seconds otherwise, at a frame whose draw is held anyway
/// (RenderDelay) when one comes within [wait] seconds.
class SnapshotSchedule {
  SnapshotSchedule({this.every = 180, this.sceneGap = 20, this.wait = 30});

  /// The default schedule, or with `MCSM_SNAPSHOT_EVERY=<s>` (checks and
  /// tests) one every that many seconds of game time and at scene opens at
  /// most that often, without waiting for a held frame.
  factory SnapshotSchedule.fromEnvironment() {
    final every = double.tryParse(
      Platform.environment['MCSM_SNAPSHOT_EVERY'] ?? '',
    );
    if (every == null) return SnapshotSchedule();
    return SnapshotSchedule(every: every, sceneGap: every, wait: 0);
  }

  final double every, sceneGap, wait;
  double? _last;
  int? _opens;
  double? _dueSince;

  /// Whether to take one after this frame of [g], and why. [held]: the
  /// player isn't waiting for the sim now (it loads a new scene's host).
  String? due(GameSession g, {bool held = false}) {
    final t = g.runtime.time;
    final last = _last ??= t;
    final opened = _opens != null && g.scenes.opens != _opens;
    _opens = g.scenes.opens;
    if (opened && t - last >= sceneGap) return 'scene';
    if (t - last < every) return null;
    if (held) return 'periodic (scene load)';
    if (g.renderHeld) return 'periodic (held frame)';
    final since = _dueSince ??= t;
    return t - since >= wait ? 'periodic' : null;
  }

  /// A snapshot was taken now.
  void taken(GameSession g) {
    _last = g.runtime.time;
    _dueSince = null;
  }
}

/// Deletes the snapshots in [dir] a run no longer needs (spec R2): every one
/// from the last [recent] seconds of game time before [now] stays, and
/// before that the latest of each [span] seconds. Returns the deleted.
List<String> pruneSnapshots(
  String dir, {
  required double now,
  double recent = 600,
  double span = 300,
}) {
  final all = GameSnapshot.list(dir);
  final keep = <String>{};
  final latestOf = <int, GameSnapshot>{};
  for (final s in all) {
    if (s.time >= now - recent) {
      keep.add(s.path);
      continue;
    }
    final b = (s.time / span).floor();
    final cur = latestOf[b];
    if (cur == null || s.frames > cur.frames) latestOf[b] = s;
  }
  keep.addAll([for (final s in latestOf.values) s.path]);
  final gone = <String>[];
  for (final s in all) {
    if (keep.contains(s.path)) continue;
    try {
      File(s.path).deleteSync();
      gone.add(s.path);
    } on FileSystemException {
      // Still being written or gone already.
    }
  }
  return gone;
}

/// The file name of a snapshot taken after [frames] route frames.
String snapshotFileName(int frames) =>
    '${frames.toString().padLeft(9, '0')}.snap';

/// A rough size note for logs.
String snapshotSize(int bytes) => bytes >= 1 << 20
    ? '${(bytes / (1 << 20)).toStringAsFixed(1)} MB'
    : '${math.max(1, bytes >> 10)} KB';
