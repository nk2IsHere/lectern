part of 'game.dart';

/// The mod's side of the memory that it shares with Lectern.
final class GameLink {
  GameLink._(this._ask);

  final int Function(int number) _ask;

  late Int64List _directory;
  late final List<Block> _blocks;
  int _moved = -1;

  late final Block _frame = _blocks[frameBlock];
  late final Block _orders = _blocks[ordersBlock];
  late final Block _changes = _blocks[changesBlock];
  late final Block _agents = _blocks[agentsBlock];
  late final Block _values = _blocks[valuesBlock];
  late final Block _playing = _blocks[playingBlock];
  late final Block _turns = _blocks[turnsBlock];
  late final Block _poses = _blocks[posesBlock];
  late final Block _bones = _blocks[bonesBlock];
  late final Block _walks = _blocks[walksBlock];
  late final WireWriter _give = WireWriter(_blocks[toHostBlock]);
  late final WireReader _take = WireReader(_blocks[toModBlock]);

  // alloc-cold: once per part
  void _bind(int address) {
    _directory = Pointer<Int64>.fromAddress(address)
        .asTypedList(directorySlots);
    _blocks = [
      for (var i = 0; i < blockCount; i++)
        Block(_directory, i * blockSlots, _grow),
    ];
  }

  // The size goes over in the slot for the bytes in use.
  void _grow(Block block, int bytes) {
    final used = block.used;
    block.used = bytes;
    _ask(GameRequest.grow.index + (_blocks.indexOf(block) << 8));
    block
      ..used = used
      ..refresh();
  }

  /// Takes the lists of blocks that have moved anew.
  void _refresh() {
    if (_moved == _directory[movedSlot]) return;
    _moved = _directory[movedSlot];
    for (final block in _blocks) {
      block.refresh();
    }
    _allWalks.forEach(_showUsable); // alloc: a block moved
  }

  /// The walk boxes that the mod asked for, by the first of their bytes.
  final _allWalks = <int, WalkTriangles>{}; // alloc: once per part

  // alloc-cold: a block moved
  void _showUsable(int at, WalkTriangles all) => all.usable =
      Uint8List.sublistView(_walks.bytes, at, at + all.usable.length);

  // alloc-cold: once per fight
  WalkTriangles _readWalks() {
    final at = _take.integer(), corners = _take.numbers();
    final normals = _take.numbers();
    return _allWalks[at] ??= WalkTriangles(
      corners,
      normals,
      Uint8List.sublistView(_walks.bytes, at, at + normals.length ~/ 3),
    );
  }

  /// Sends the request [which] with the values in [_give]. The answer is then
  /// in [_take].
  int _request(GameRequest which) {
    _give.end();
    return _send(which);
  }

  int _send(GameRequest which) {
    final answer = _ask(which.index);
    _refresh();
    _take.begin();
    return answer;
  }

  // The orders.

  int _at = 0;

  /// Begins the order [which] of [words] values.
  void _order(GameOrder which, int words) {
    var at = _orders.used >> 3;
    if ((at + words + 2) << 3 > _orders.size) {
      _send(GameRequest.refresh);
      at = 0;
      _orders.reserve((words + 2) << 3);
    }
    _orders.ints
      ..[at] = which.index
      ..[at + 1] = words;
    _at = at + 2;
    _orders.used = (_at + words) << 3;
  }

  @pragma('vm:prefer-inline')
  void _int(int value) => _orders.ints[_at++] = value;
  @pragma('vm:prefer-inline')
  void _double(double value) => _orders.floats[_at++] = value;

  final _texts = <String, int>{}; // alloc: once per part

  /// The number of the text [value], which its first use gives it.
  int _text(String value) => _texts[value] ?? _newText(value);

  // alloc-cold: the first use of a text
  int _newText(String value) {
    final id = _texts[value] = _texts.length;
    _textOrder(GameOrder.text, value);
    return id;
  }

  // alloc-cold: a text in full
  void _textOrder(GameOrder which, String value) =>
      _bytesOrder(which, utf8.encode(value));

  // alloc-cold: some bytes in an order
  void _bytesOrder(GameOrder which, List<int> bytes) {
    _order(which, 1 + ((bytes.length + 7) >> 3));
    _int(bytes.length);
    _orders.bytes.setAll(_at << 3, bytes);
  }

  /// Notes that the row [row] of a [kind] changed.
  void _changed(int kind, int row) {
    final at = _changes.used >> 3;
    if ((at + 1) << 3 > _changes.size) {
      _send(GameRequest.refresh);
      return _changed(kind, row);
    }
    _changes
      ..ints[at] = row << changeShift | kind
      ..used = (at + 1) << 3;
  }

  // The objects of the game.

  final _allAgents = <Agent?>[]; // alloc: once per part

  // alloc-cold: a request for an agent
  /// Reads an agent, or null.
  Agent? _readAgent() {
    final id = _take.integer();
    if (id < 0) return null;
    return _agent(id, _take.text());
  }

  Agent _agent(int id, String name) {
    while (_allAgents.length <= id) {
      _allAgents.add(null);
    }
    return _allAgents[id] ??= Agent._(this, id, name);
  }

  Agent? _known(int id) {
    if (id < 0) return null;
    final had = id < _allAgents.length ? _allAgents[id] : null;
    return had ?? _nameOf(id);
  }

  // alloc-cold: the first look at a holder
  Agent? _nameOf(int id) {
    _give
      ..begin()
      ..integer(id);
    _request(GameRequest.readAgent);
    return _readAgent();
  }
}
