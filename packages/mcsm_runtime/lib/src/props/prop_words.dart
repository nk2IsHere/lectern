// A record's value in its four words.
part of 'property_store.dart';

/// The forms of a value in a record's words. The low byte of the info's
/// form word holds the form. A list holds its length, the ints among its
/// elements and its element type above it. A Symbol or a handle holds
/// whether its decorative name follows. A value of the object form is only
/// in the store's value table.
const _formObject = 0,
    _formBool = 1,
    _formInt = 2,
    _formDouble = 3,
    _formString = 4,
    _formSym = 5,
    _formHandle = 6,
    _formList = 7;

/// The element types of a list form. A list of another type, or a typed
/// list, keeps the object form.
const _listDynamic = 0, _listDouble = 1, _listNum = 2, _listInt = 3;

/// The bit of a Symbol or a handle with its decorative second key.
const _formNamed = 0x100;

/// The words a record's value takes.
const _wordsPer = 4;

/// [v]'s form in the words at [at] of the store of rows [r], written
/// there. A value that the words cannot give back as the same Dart value
/// gets the object form and leaves the words.
int _encodeWords(_PropRows r, int at, Object? v) {
  switch (v) {
    case bool():
      r.wordBits[at] = v ? 1 : 0;
      return _formBool;
    case int():
      r.wordBits[at] = v;
      return _formInt;
    case double():
      r.wordFloats[at] = v;
      return _formDouble;
    case String():
      r.wordBits[at] = r.stringId(v);
      return _formString;
    case List():
      return _encodeList(r, at, v);
    case LinkedHashMap():
      return _encodeNamed(r, at, v);
  }
  return _formObject;
}

int _encodeList(_PropRows r, int at, List v) {
  final n = v.length;
  if (n == 0 || n > _wordsPer || v is TypedData) return _formObject;
  final int type;
  if (v is List<double>) {
    type = _listDouble;
  } else if (v is List<int>) {
    type = _listInt;
  } else if (v is List<num>) {
    type = _listNum;
  } else if (v is List<Object>) {
    return _formObject;
  } else {
    type = _listDynamic;
  }
  var ints = 0;
  for (var k = 0; k < n; k++) {
    final e = v[k];
    if (e is double) {
      r.wordFloats[at + k] = e;
    } else if (e is int) {
      r.wordBits[at + k] = e;
      ints |= 1 << k;
    } else {
      return _formObject;
    }
  }
  return _formList | n << 8 | ints << 12 | type << 16;
}

/// A Symbol (`$sym`) or a handle (`$handle`) map with its String and,
/// second, its decorative name or file.
int _encodeNamed(_PropRows r, int at, Map v) {
  if (v is! Map<String, dynamic> || v is Map<String, Object>) {
    return _formObject;
  }
  final n = v.length;
  if (n != 1 && n != 2) return _formObject;
  final int form;
  final String second;
  final Object? id;
  if (v.containsKey(r'$sym')) {
    form = _formSym;
    second = 'name';
    id = v[r'$sym'];
  } else if (v.containsKey(r'$handle')) {
    form = _formHandle;
    second = 'file';
    id = v[r'$handle'];
  } else {
    return _formObject;
  }
  if (id is! String) return _formObject;
  if (n == 1) {
    r.wordBits[at] = r.stringId(id);
    return form;
  }
  // The decorative key second, as the map's order gives it back.
  final named = v[second];
  if (named is! String || _firstKey(v) == second) return _formObject;
  r.wordBits[at] = r.stringId(id);
  r.wordBits[at + 1] = r.stringId(named);
  return form | _formNamed;
}

/// The first key of [m], taken through a top-level function without an
/// iterator.
Object? _firstKey(Map m) {
  _first = _noKey;
  m.forEach(_takeFirst);
  return _first;
}

const _noKey = Object();
Object? _first;

void _takeFirst(Object? k, Object? v) {
  if (identical(_first, _noKey)) _first = k;
}

/// The value of [form] in the words at [at] of [bits] and [floats], with
/// the Strings of [strings].
Object? _decodeWords(
  int form,
  Int64List bits,
  Float64List floats,
  int at,
  List<String?> strings,
) {
  switch (form & 0xFF) {
    case _formBool:
      return bits[at] != 0;
    case _formInt:
      return bits[at];
    case _formDouble:
      // alloc: a value given back from its words, at a replica's apply
      return floats[at];
    case _formString:
      return strings[bits[at]];
    case _formSym:
      return _decodeNamed(form, r'$sym', 'name', bits, at, strings);
    case _formHandle:
      return _decodeNamed(form, r'$handle', 'file', bits, at, strings);
    case _formList:
      return _decodeList(form, bits, floats, at);
  }
  throw StateError('no value in the words of form $form');
}

Map<String, dynamic> _decodeNamed(
  int form,
  String key,
  String second,
  Int64List bits,
  int at,
  List<String?> strings,
) {
  // alloc: a value given back from its words, at a replica's apply
  return {
    key: strings[bits[at]],
    if (form & _formNamed != 0) second: strings[bits[at + 1]],
  };
}

List<Object?> _decodeList(
  int form,
  Int64List bits,
  Float64List floats,
  int at,
) {
  final n = form >> 8 & 0xF, ints = form >> 12 & 0xF;
  final out = _newList(form >> 16 & 0xF, n);
  for (var k = 0; k < n; k++) {
    out[k] = ints & 1 << k != 0 ? bits[at + k] : floats[at + k];
  }
  return out;
}

/// A growable list of [n] elements of the element type of a list form's
/// [type], for a list value given back from its words.
List<Object?> _newList(int type, int n) {
  switch (type) {
    case _listDouble:
      // alloc: a list value given back, at a replica's apply
      return List<double>.filled(n, 0, growable: true);
    case _listInt:
      // alloc: a list value given back, at a replica's apply
      return List<int>.filled(n, 0, growable: true);
    case _listNum:
      // alloc: a list value given back, at a replica's apply
      return List<num>.filled(n, 0, growable: true);
  }
  // alloc: a list value given back, at a replica's apply
  return List<dynamic>.filled(n, null, growable: true);
}

/// Whether [a] and [b] are the same value with the same element types,
/// the same order of a map's keys and the same bits of a double. A list's
/// or a map's element type of `dynamic` and of `Object?` count as one.
bool _sameValue(Object? a, Object? b) {
  if (a is double) {
    return b is double &&
        ((a == b && a.isNegative == b.isNegative) || (a.isNaN && b.isNaN));
  }
  if (a is List) {
    if (b is! List ||
        a.length != b.length ||
        (a is List<double>) != (b is List<double>) ||
        (a is List<int>) != (b is List<int>) ||
        (a is List<num>) != (b is List<num>) ||
        (a is List<Object>) != (b is List<Object>) ||
        (a is TypedData) != (b is TypedData)) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (!_sameValue(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map) {
    if (b is! Map ||
        a.length != b.length ||
        (a is Map<String, dynamic>) != (b is Map<String, dynamic>) ||
        (a is Map<String, Object>) != (b is Map<String, Object>)) {
      return false;
    }
    // alloc: the check of the words only
    final ka = a.keys.toList(), kb = b.keys.toList();
    for (var i = 0; i < ka.length; i++) {
      if (ka[i] != kb[i] || !_sameValue(a[ka[i]], b[kb[i]])) return false;
    }
    return true;
  }
  return a.runtimeType == b.runtimeType && a == b;
}
