import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

/// Memory that Lectern and a mod both see, at one address of the process.
///
/// Its address, its size and the bytes in use are in three slots of a
/// directory. Lectern allocates it. It moves when it grows, and the other
/// side takes its lists anew with [refresh].
final class Block {
  Block(this._directory, this._slot, this._grow) {
    refresh();
  }

  final Int64List _directory;
  final int _slot;

  /// Makes room for that many bytes.
  final void Function(Block block, int bytes) _grow;
  int _address = 0;

  Uint8List bytes = Uint8List(0);
  Int64List ints = Int64List(0);
  Float64List floats = Float64List(0);

  int get address => _directory[_slot];
  int get size => _directory[_slot + 1];

  /// The bytes in use, a number that either side sets for the other.
  int get used => _directory[_slot + 2];
  set used(int bytes) => _directory[_slot + 2] = bytes;

  void refresh() {
    if (_address != address) _show();
  }

  // alloc-cold: a block moved
  void _show() {
    _address = address;
    final at = Pointer<Uint8>.fromAddress(_address);
    bytes = at.asTypedList(size);
    ints = at.cast<Int64>().asTypedList(size >> 3);
    floats = at.cast<Double>().asTypedList(size >> 3);
  }

  /// Makes room for [size] bytes and keeps those that are there.
  void reserve(int bytes) {
    if (bytes > size) _grow(this, bytes);
  }

  /// Gives the block the memory at [address] with [size] bytes.
  void moveTo(int address, int size) {
    _directory[_slot] = address;
    _directory[_slot + 1] = size;
    refresh();
  }
}

/// Writes values into a [Block] one after the other, each on eight bytes. A
/// text and a list of bytes have their length before them.
final class WireWriter {
  WireWriter(this.block);
  final Block block;

  /// The place of the next value, in words of eight bytes.
  int at = 0;

  void begin() => at = 0;

  /// Ends the values for the other side.
  void end() => block.used = at << 3;

  void _room(int words) {
    if ((at + words) << 3 > block.size) block.reserve((at + words) << 3);
  }

  void integer(int value) {
    _room(1);
    block.ints[at++] = value;
  }

  void number(double value) {
    _room(1);
    block.floats[at++] = value;
  }

  void flag(bool value) => integer(value ? 1 : 0);

  // alloc-cold: a request or a call with a text
  void text(String value) => bytes(utf8.encode(value));

  void bytes(List<int> value) {
    final words = (value.length + 7) >> 3;
    _room(words + 1);
    block.ints[at++] = value.length;
    block.bytes.setAll(at << 3, value);
    at += words;
  }

  // alloc-cold: as above
  void texts(Iterable<String> all) {
    integer(all.length);
    all.forEach(text);
  }

  void numbers(List<double> all) {
    integer(all.length);
    _room(all.length);
    block.floats.setAll(at, all);
    at += all.length;
  }
}

/// Reads what a [WireWriter] wrote.
final class WireReader {
  WireReader(this.block);
  final Block block;
  int at = 0;

  void begin() {
    block.refresh();
    at = 0;
  }

  bool get isDone => at << 3 >= block.used;

  int integer() => block.ints[at++];
  double number() => block.floats[at++];
  bool flag() => integer() != 0;

  // alloc-cold: an answer or a call with a text
  String text() {
    final length = integer(), from = at << 3;
    at += (length + 7) >> 3;
    return utf8.decode(Uint8List.sublistView(block.bytes, from, from + length));
  }

  // alloc-cold: as above
  /// A copy of the bytes.
  Uint8List bytes() {
    final length = integer(), from = at << 3;
    at += (length + 7) >> 3;
    return Uint8List.fromList(
      Uint8List.sublistView(block.bytes, from, from + length),
    );
  }

  // alloc-cold: as above
  List<String> texts() => [for (var n = integer(); n > 0; n--) text()];

  // alloc-cold: as above
  Float64List numbers() {
    final length = integer(), from = at;
    at += length;
    return Float64List.fromList(
      Float64List.sublistView(block.floats, from, from + length),
    );
  }
}
