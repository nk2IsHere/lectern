// The sim's event ring: the one-shot events of each frame in native memory
// that the player's isolate reads in place, in place of the frame message.
import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'frame.dart';

/// The place of a frame's events in an event ring: the ring's address and
/// its size in bytes, 0 for none, and the ring's end after the frame's
/// record, 0 when the frame message holds the events.
final class FrameEventsAt {
  const FrameEventsAt(this.address, this.bytes, this.end);

  final int address, bytes, end;
}

/// The bytes before the records. The first word is the reader's place.
const _head = 64;

/// The record that marks the rest of a lap as unused.
const _pad = 0xFFFFFFFF;

/// A ring of the frames' event records in native memory that the sim
/// writes and one reader on another isolate reads. A record is its payload's
/// length in UTF-16 code units, the frame and the payload, the JSON of the
/// frame's events, padded to 8 bytes. Places are counts of bytes since the
/// start, which only grow. The reader writes the place up to which it read
/// into the first word, and the sim writes no byte that the reader has not
/// read. A frame whose record finds no room keeps its events in the frame
/// message.
final class EventRing {
  /// A ring of [bytes] bytes, a power of two.
  EventRing({this.bytes = 1 << 18})
    : assert(bytes & (bytes - 1) == 0),
      // alloc: a ring, once per extractor
      _memory = calloc<Uint8>(_head + bytes) {
    _finalizer.attach(this, _memory, detach: this);
    _words = _memory.cast<Uint64>().asTypedList(_head ~/ 8);
    _data = (_memory + _head).asTypedList(bytes);
    _view = _data.buffer.asByteData(_data.offsetInBytes, bytes);
  }

  static final _finalizer = Finalizer<Pointer<Uint8>>(calloc.free);

  final int bytes;
  final Pointer<Uint8> _memory;
  late final Uint64List _words;
  late final Uint8List _data;
  late final ByteData _view;

  /// The place after the last record written.
  int _end = 0;

  /// Records written, and frames whose events found no room.
  int written = 0, full = 0;

  /// The ring's place for a frame message whose events it holds up to
  /// [end].
  FrameEventsAt at(int end) =>
      // alloc: the place of a frame with events
      FrameEventsAt(_address, bytes, end);

  late final int _address = _memory.address;

  /// Writes [frame]'s events [json] as one record. Returns the ring's end
  /// after it, or 0 when it found no room.
  int write(int frame, String json) {
    final units = json.length;
    final need = 8 + ((units * 2 + 7) & ~7);
    final read = _words[0];
    var at = _end & (bytes - 1);
    var lap = 0;
    if (bytes - at < need) lap = bytes - at;
    if (need + lap > bytes - (_end - read)) {
      full++;
      return 0;
    }
    final d = _view;
    if (lap > 0) {
      if (lap >= 4) d.setUint32(at, _pad, Endian.host);
      _end += lap;
      at = 0;
    }
    d
      ..setUint32(at, units, Endian.host)
      ..setUint32(at + 4, frame, Endian.host);
    for (var i = 0; i < units; i++) {
      d.setUint16(at + 8 + i * 2, json.codeUnitAt(i), Endian.host);
    }
    _end += need;
    written++;
    return _end;
  }
}

/// The reader of an [EventRing] on the isolate that applies the frames. It
/// fills each frame's event fields from the ring before anything reads
/// them, in the frames' order.
final class EventRingReader {
  int _address = 0, _bytes = 0;
  Uint64List? _words;
  Uint8List? _data;
  ByteData? _view;

  /// The place up to which this reader read.
  int _read = 0;

  /// Fills the event fields of [f] from its record when the ring holds
  /// them.
  void fill(FrameSnapshot f) {
    final at = f.events;
    if (at.end == 0) return;
    if (at.address != _address) {
      _address = at.address;
      _bytes = at.bytes;
      final m = Pointer<Uint8>.fromAddress(at.address);
      _words = m.cast<Uint64>().asTypedList(_head ~/ 8);
      final data = _data = (m + _head).asTypedList(at.bytes);
      _view = data.buffer.asByteData(data.offsetInBytes, at.bytes);
      _read = 0;
    }
    final data = _data!, bytes = _bytes, d = _view!;
    while (_read < at.end) {
      final p = _read & (bytes - 1);
      final units = bytes - p >= 4 ? d.getUint32(p, Endian.host) : _pad;
      if (units == _pad) {
        _read += bytes - p;
        continue;
      }
      final text = data.buffer.asUint16List(data.offsetInBytes + p + 8, units);
      _apply(f, String.fromCharCodes(text));
      _read += 8 + ((units * 2 + 7) & ~7);
    }
    _words![0] = _read;
  }
}

/// The JSON of a frame's events, null when it has none.
String? encodeFrameEvents({
  required List<Map<String, Object?>>? log,
  required List<String> visibility,
  required List<String> preloads,
  required List<String> upcoming,
  required List<({String scene, double at})> scheduled,
  required List<(double, double)> cursorSets,
  required List<String> savePreviews,
}) {
  if ((log == null || log.isEmpty) &&
      visibility.isEmpty &&
      preloads.isEmpty &&
      upcoming.isEmpty &&
      scheduled.isEmpty &&
      cursorSets.isEmpty &&
      savePreviews.isEmpty) {
    return null;
  }
  return _encode(
    log,
    visibility,
    preloads,
    upcoming,
    scheduled,
    cursorSets,
    savePreviews,
  );
}

// alloc-cold: a frame with events
String? _encode(
  List<Map<String, Object?>>? log,
  List<String> visibility,
  List<String> preloads,
  List<String> upcoming,
  List<({String scene, double at})> scheduled,
  List<(double, double)> cursorSets,
  List<String> savePreviews,
) {
  try {
    return jsonEncode({
      if (log != null && log.isNotEmpty) 'l': log,
      if (visibility.isNotEmpty) 'v': visibility,
      if (preloads.isNotEmpty) 'p': preloads,
      if (upcoming.isNotEmpty) 'u': upcoming,
      if (scheduled.isNotEmpty)
        's': [
          for (final s in scheduled) [s.scene, s.at],
        ],
      if (cursorSets.isNotEmpty)
        'c': [
          for (final (x, y) in cursorSets) [x, y],
        ],
      if (savePreviews.isNotEmpty) 'w': savePreviews,
    });
  } on JsonUnsupportedObjectError {
    // A value that JSON does not hold, such as NaN: the frame message
    // carries the events.
    return null;
  }
}

// alloc-cold: a frame with events
void _apply(FrameSnapshot f, String json) {
  final m = jsonDecode(json) as Map<String, Object?>;
  List<String> strings(Object? v) => [for (final s in v! as List) s as String];
  if (m['l'] case final List l) {
    f.logTail = [
      ...?f.logTail,
      for (final line in l) (line as Map).cast<String, Object?>(),
    ];
  }
  if (m['v'] case final v?) {
    f.visibilityChanged = [...f.visibilityChanged, ...strings(v)];
  }
  if (m['p'] case final v?) {
    f.preloadRequests = [...f.preloadRequests, ...strings(v)];
  }
  if (m['u'] case final v?) f.upcoming = [...f.upcoming, ...strings(v)];
  if (m['s'] case final List v) {
    f.scheduled = [
      ...f.scheduled,
      for (final e in v)
        (scene: (e as List)[0] as String, at: (e[1] as num).toDouble()),
    ];
  }
  if (m['c'] case final List v) {
    f.cursorSets = [
      ...f.cursorSets,
      for (final e in v)
        (((e as List)[0] as num).toDouble(), (e[1] as num).toDouble()),
    ];
  }
  if (m['w'] case final v?) {
    f.savePreviews = [...f.savePreviews, ...strings(v)];
  }
}
