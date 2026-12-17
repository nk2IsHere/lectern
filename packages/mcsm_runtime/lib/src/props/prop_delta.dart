// A tracked store's delta as key records copied from the records' words.
part of 'property_store.dart';

/// The key records of the next [PropDelta], kept between deltas. A key's
/// value is copied from its record's words. A value of the object form
/// goes as the [PropValue].
final class _DeltaOut {
  Int64List _buf = Int64List(64 * _keyWords);

  /// The keys written since the last [take].
  int n = 0;
  List<PropValue>? objects;

  /// The type names below this id were sent.
  int typesSent = 0;

  /// Starts the next delta.
  void begin() {
    n = 0;
    objects = null;
  }

  /// The record of [crc] in [set], or a removed key when the set lacks it.
  void key(PropSet set, int crc) {
    final i = set._find(crc);
    if (i >= 0 && set._valueAt(i) != null) {
      record(set, i);
      return;
    }
    final at = _room();
    final b = _buf;
    b[at] = crc;
    b[at + 1] = _removedForm;
    b.fillRange(at + 2, at + _keyWords, 0);
  }

  /// Record [i] of [set], a held one.
  void record(PropSet set, int i) {
    final r = set._rows;
    final inf = set._inf + i * _infoWords, rec = set._rec + i;
    final form = r.info[inf + 3];
    final at = _room();
    final b = _buf;
    b[at] = r.crc[rec];
    b[at + 1] = form;
    b[at + 2] = r.info[inf];
    final w = set._wrd + i * _wordsPer;
    b.setRange(at + 3, at + _keyWords, r.wordBits, w);
    if (form == _formObject) {
      // alloc: a frame that sends a value of the object form
      (objects ??= []).add(r.values[rec]!);
    }
  }

  int _room() {
    final at = n++ * _keyWords;
    if (at + _keyWords > _buf.length) _grow();
    return at;
  }

  // alloc-cold: a delta of more keys than any before
  void _grow() => _buf = Int64List(_buf.length * 2)..setAll(0, _buf);

  /// The key records of the delta.
  Int64List take() {
    final len = n * _keyWords;
    // alloc: a frame's changed keys, which the replicas get
    return Int64List(len)..setRange(0, len, _buf);
  }
}

/// A replica's type names and Strings by the tracked store's ids.
final class _DeltaIn {
  final types = <String>[];
  final strings = <String?>[];

  /// Takes the type names and Strings new in [d].
  void begin(PropDelta d) {
    if (d.types.isNotEmpty) {
      types
        ..length = d.typesFrom
        ..addAll(d.types);
    }
    final ids = d.stringIds;
    for (var i = 0; i < ids.length; i++) {
      final id = ids[i];
      if (id >= strings.length) strings.length = id + 1;
      strings[id] = d.strings[i];
    }
  }

  /// The value of the key record at [at] of [bits] (as doubles [floats]),
  /// with the object form's from [d].
  PropValue value(
    PropDelta d,
    Int64List bits,
    Float64List floats,
    int at,
    int object,
  ) {
    final form = bits[at + 1];
    if (form == _formObject) return d.objects[object];
    // alloc: a value given back from its words, at a replica's apply
    return PropValue(
      types[bits[at + 2]],
      _decodeWords(form, bits, floats, at + 3, strings),
    );
  }
}

extension on PropertyStore {
  /// A delta of [sets] with the type names and the Strings new since the
  /// last one.
  PropDelta _delta(List<PropSetChange> sets) {
    final out = _out, r = _rows;
    final typesFrom = out.typesSent;
    final types = typesFrom == r.types.length
        ? const <String>[]
        : r.types.sublist(typesFrom);
    out.typesSent = r.types.length;
    var ids = const <int>[];
    var strings = const <String>[];
    final fresh = r.newStrings!;
    if (fresh.isNotEmpty) {
      // A String let go since has no record in the delta.
      // alloc: the Strings new in a frame, a few in a scene
      ids = <int>[];
      // alloc: the Strings new in a frame, a few in a scene
      strings = <String>[];
      for (final id in fresh) {
        if (r.strings[id] case final s?) {
          ids.add(id);
          strings.add(s);
        }
      }
      fresh.clear();
    }
    return PropDelta(
      sets,
      keys: out.take(),
      objects: out.objects ?? const [],
      typesFrom: typesFrom,
      types: types,
      stringIds: ids,
      strings: strings,
    );
  }
}
