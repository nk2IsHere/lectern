// A tracked store's delta as key records copied from the records' words.
part of 'property_store.dart';

/// The key records of the next [PropDelta], kept between deltas. A key's
/// value is copied from its record's words, as many as its form takes. A
/// value of the object form goes as the [PropValue].
final class _DeltaOut {
  Int64List _buf = Int64List(512);

  /// The words and the keys written since the last [take].
  int n = 0, keys = 0;
  List<PropValue>? objects;

  /// The type names below this id were sent.
  int typesSent = 0;

  /// Starts the next delta.
  void begin() {
    n = keys = 0;
    objects = null;
  }

  /// The record of [crc] in [set], or a removed key when the set lacks it.
  void key(PropSet set, int crc) {
    final i = set._find(crc);
    if (i >= 0 && set._valueAt(i) != null) {
      record(set, i);
      return;
    }
    final at = _room(2);
    _buf
      ..[at] = crc
      ..[at + 1] = _removedForm;
  }

  /// Record [i] of [set], a held one.
  void record(PropSet set, int i) {
    final r = set._rows;
    final inf = set._inf + i * _infoWords, rec = set._rec + i;
    final form = r.info[inf + 3], words = _formWords(form);
    final at = _room(2 + words);
    final b = _buf;
    b[at] = r.crc[rec];
    b[at + 1] = form | r.info[inf] << 32;
    if (words > 0) {
      final w = set._wrd + i * _wordsPer;
      b.setRange(at + 2, at + 2 + words, r.wordBits, w);
    } else if (form == _formObject) {
      // alloc: a frame that sends a value of the object form
      (objects ??= []).add(r.values[rec]!);
    }
  }

  int _room(int words) {
    keys++;
    final at = n;
    n += words;
    if (n > _buf.length) _grow();
    return at;
  }

  // alloc-cold: a delta of more keys than any before
  void _grow() => _buf = Int64List(_buf.length * 2)..setAll(0, _buf);

  /// The key records of the delta.
  Int64List take() {
    // alloc: a frame's changed keys, which the replicas get
    return Int64List(n)..setRange(0, n, _buf);
  }
}

/// The value words that a value of [form] takes in a key record.
int _formWords(int form) => switch (form & 0xFF) {
  _formBool || _formInt || _formDouble || _formString => 1,
  _formSym || _formHandle => form & _formNamed != 0 ? 2 : 1,
  _formList => form >> 8 & 0xF,
  _ => 0,
};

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

  /// The value of the key record at [at] of [bits] (as doubles [floats])
  /// with the head [head], or [d]'s object [object] for the object form.
  PropValue value(
    PropDelta d,
    Int64List bits,
    Float64List floats,
    int at,
    int head,
    int object,
  ) {
    final form = head & 0xFFFFFFFF;
    if (form == _formObject) return d.objects[object];
    // alloc: a value given back from its words, at a replica's apply
    return PropValue(
      types[head >>> 32],
      _decodeWords(form, bits, floats, at + 2, strings),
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
