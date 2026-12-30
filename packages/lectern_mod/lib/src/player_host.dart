import 'dart:typed_data';

import 'package:prismarine_programs/host.dart';

import 'display.dart';
import 'last_pass.dart';
import 'player.dart';
import 'protocol.dart';
import 'rows.dart';

/// The orders of a mod, which Lectern carries out.
abstract interface class PlayerOrders {
  /// Sets the player's option [name], or removes it for null.
  void setOption(String name, String? value);

  /// Asks the window for [range].
  void showRange(DisplayRange range);

  /// Opens the page [name] of the mod.
  void openPage(String name);

  /// Closes the page of the mod.
  void closePage();

  /// The mod gives another [PlayerHost.lastPass] than before.
  void lastPassChanged();

  /// The mod ended for [reason] and answers no more calls. A call finds this
  /// out, so it can come in the middle of a build or of a frame.
  void ended(String reason);
}

/// Lectern's side of a mod's [Player].
final class PlayerHost {
  PlayerHost._(this._part, this._orders);

  /// Joins the part of the program [handle] in this isolate. [log] gets the
  /// text of each exception of the mod.
  factory PlayerHost.join(
    ProgramHandle handle,
    PlayerOrders orders, {
    void Function(String text)? log,
  }) => PlayerHost._(
    handle.join(
      playerPart,
      input: _inputBytes,
      output: _outputBytes,
      limit: _limit,
      onLog: log,
    ),
    orders,
  );

  /// Makes the part in this isolate from its constructor, for tests.
  factory PlayerHost.direct(
    Player Function() player,
    PlayerOrders orders, {
    void Function(String text)? log,
  }) => PlayerHost._(
    HostPart.direct(
      player,
      input: _inputBytes,
      output: _outputBytes,
      onLog: log,
    ),
    orders,
  );

  static const _inputBytes = 4096, _outputBytes = 2 * lastPassBytes;

  /// The time of a call in milliseconds. A frame waits for the last pass.
  static const _limit = 50;

  final HostPart _part;
  final PlayerOrders _orders;

  LastPass? _lastPass;
  String _lastPassJson = 'null';

  /// The mod's last pass, or null while it has none.
  LastPass? get lastPass => _lastPass;

  /// The reason why the mod ended, or null while it runs.
  String? get endReason => _part.endReason;

  /// Whether the mod runs no more calls.
  bool get isEnded => _part.isEnded;

  /// Gives the mod the player's options.
  void options(Map<String, String> options) => _give(optionsCall, options);

  /// Gives the mod the facts of the display.
  void display(Display display) => _give(displayCall, display.toJson());

  /// Ends the frames of the renderer [renderer] for the mod.
  void rendererClosed(int renderer) => _give(rendererClosedCall, renderer);

  /// The rows of the mod for the settings' [tab].
  List<SettingRow> settings(String tab) {
    writeJson(_part.input, tab);
    if (_part.call(rowsCall) != ProgramCall.done) return _gone(const []);
    return [
      for (final row in readJson(_part.output)! as List)
        SettingRow.fromJson((row as Map).cast(), _rowSet),
    ];
  }

  /// The values of the page [name], by item and by key.
  Map<String, Map<String, Object>> page(String name) {
    writeJson(_part.input, name);
    if (_part.call(pageCall) != ProgramCall.done) return _gone(const {});
    return {
      for (final MapEntry(:key, :value)
          in (readJson(_part.output)! as Map<String, Object?>).entries)
        key: (value! as Map).cast(),
    };
  }

  /// Gives the mod an input of its page [name].
  void pageInput(String name, PageInput input) =>
      _give(pageInputCall, [name, input.item, input.action, input.value]);

  /// Runs the last pass for a frame. Returns the size of its values in bytes,
  /// which are then in [frameValues], or 0 to show the frame as it is.
  int drawFrame(
    int renderer, {
    required bool displayValues,
    required double brightness,
    required double seconds,
  }) {
    _part.input.floats
      ..[frameRenderer] = renderer.toDouble()
      ..[frameDisplayValues] = displayValues ? 1 : 0
      ..[frameBrightness] = brightness
      ..[frameSeconds] = seconds;
    if (_part.step() != ProgramCall.done) return _gone(0);
    return _part.output.used;
  }

  /// The memory that holds the values of the last [drawFrame] at its start.
  Uint8List get frameValues => _part.output.bytes;

  /// Ends the part.
  void leave() => _part.leave();

  void _rowSet(String id, double value) => _give(rowSetCall, [id, value]);

  void _give(int number, Object? facts) {
    if (_part.isEnded) return;
    writeJson(_part.input, facts);
    if (_part.call(number) != ProgramCall.done) return _gone(null);
    final answer = readJson(_part.output)! as Map;
    // The orders may call the mod again.
    final pass = answer['lastPass'];
    if ('$pass' != _lastPassJson) {
      _lastPassJson = '$pass';
      _lastPass = pass == null ? null : LastPass.fromJson((pass as Map).cast());
      _orders.lastPassChanged();
    }
    for (final order in answer['orders']! as List) {
      switch (order) {
        case ['set', final String name, final String? value]:
          _orders.setOption(name, value);
        case ['range', final Map range]:
          _orders.showRange(DisplayRange.fromJson(range.cast()));
        case ['open', final String name]:
          _orders.openPage(name);
        case ['close']:
          _orders.closePage();
      }
    }
  }

  bool _toldEnd = false;

  /// Takes the last pass away when the mod has ended, and says so once.
  T _gone<T>(T nothing) {
    if (_part.endReason case final reason? when !_toldEnd) {
      _toldEnd = true;
      _orders.ended(reason);
    }
    if (_part.isEnded && _lastPass != null) {
      _lastPass = null;
      _lastPassJson = 'null';
      _orders.lastPassChanged();
    }
    return nothing;
  }
}
