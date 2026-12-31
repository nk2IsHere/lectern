import 'dart:typed_data';

import 'package:prismarine_programs/host.dart';

import 'display.dart';
import 'drawing/drawn_list.dart';
import 'drawing/screen_values.dart';
import 'last_pass.dart';
import 'mod_folders.dart';
import 'pipeline_states.dart';
import 'player.dart';
import 'protocol.dart';
import 'rows.dart';
import 'tool.dart';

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

  /// The mod gives other [PlayerHost.pipelineStates] than before.
  void pipelineStatesChanged();

  /// The panel of the mod's tool may be another one after an input.
  void toolChanged();

  /// Puts [text] on the clipboard.
  void copyText(String text);

  /// Lets the looks take their options again.
  void refreshLook();

  /// Calls [PlayerHost.woken] once after [delay].
  void wakeAfter(Duration delay);

  /// The mod ended for [reason] and answers no more calls. A call finds this
  /// out, so it can come in the middle of a build or of a frame.
  void ended(String reason);
}

/// Lectern's side of a mod's [Player].
final class PlayerHost {
  PlayerHost._(this._part, this._orders, ModFolders folders, this._log) {
    writeJson(_input, folders.toJson());
    if (_part.call(aboutCall) != ProgramCall.done) return;
    final about = readJson(_output)! as Map;
    drawsLast = about['drawsLast'] as bool;
    screens = (about['screens']! as List).cast();
    pictures = (about['pictures']! as List).cast();
    replaces = (about['replaces'] as Map?)?.cast() ?? const {};
    toolTitle = about['tool'] as String?;
  }

  /// The screens that the mod draws, and the pictures that it wants loaded.
  List<String> screens = const [], pictures = const [];

  /// The screens of Lectern that the mod draws, by their names, each with the one
  /// of [screens] that draws it.
  Map<String, String> replaces = const {};

  /// Whether the mod may draw the last pass.
  bool drawsLast = false;

  /// The name of the mod's tool, or null for a mod without one.
  String? toolTitle;

  /// Joins the part of the program [handle] in this isolate. [log] gets the
  /// text of each exception of the mod.
  factory PlayerHost.join(
    ProgramHandle handle,
    PlayerOrders orders, {
    required ModFolders folders,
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
    folders,
    log,
  );

  /// Makes the part in this isolate from its constructor, for tests.
  factory PlayerHost.direct(
    Player Function() player,
    PlayerOrders orders, {
    required ModFolders folders,
    void Function(String text)? log,
  }) => PlayerHost._(
    HostPart.direct(
      player,
      input: _inputBytes,
      output: _outputBytes,
      onLog: log,
    ),
    orders,
    folders,
    log,
  );

  static const _inputBytes = 4096, _outputBytes = 2 * lastPassBytes;

  /// The time of a call in milliseconds. A frame waits for the last pass.
  static const _limit = 50;

  /// The time of a call for the tool, which can read the mod's files. Only a
  /// developer sees that the game waits.
  static const _toolLimit = 2000;

  final HostPart _part;
  final PlayerOrders _orders;
  final void Function(String text)? _log;
  bool _left = false;

  // The areas of the part, whose memory is freed when it is left.
  ProgramArea get _input => _alive.input;
  ProgramArea get _output => _alive.output;
  HostPart get _alive => _left ? throw StateError('The mod was left.') : _part;

  LastPass? _lastPass;
  String _lastPassJson = 'null';

  /// The mod's last pass, or null while it has none.
  LastPass? get lastPass => _lastPass;

  /// The pipeline states that the mod asks for, or null.
  PipelineStates? get pipelineStates => _states;
  PipelineStates? _states;
  String _statesJson = 'null';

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

  /// The rows of the mod for the settings' [tab]. With [preparing] they can show
  /// how many of the pipeline states are made.
  List<SettingRow> settings(String tab, {({int done, int all})? preparing}) {
    writeJson(_input, [tab, preparing?.done, preparing?.all]);
    if (_part.call(rowsCall) != ProgramCall.done) return _gone(const []);
    return [
      for (final row in readJson(_output)! as List)
        SettingRow.fromJson((row as Map).cast(), _rowSet),
    ];
  }

  /// The values of the page [name], by item and by key.
  Map<String, Map<String, Object>> page(String name) {
    writeJson(_input, name);
    if (_part.call(pageCall) != ProgramCall.done) return _gone(const {});
    return {
      for (final MapEntry(:key, :value)
          in (readJson(_output)! as Map<String, Object?>).entries)
        key: (value! as Map).cast(),
    };
  }

  /// Gives the mod an input of its page [name].
  void pageInput(String name, PageInput input) =>
      _give(pageInputCall, [name, input.item, input.action, input.value]);

  /// The panel of the mod's tool while the game shows [view], or null. Its parts
  /// give their inputs to the mod.
  ToolPanel? tool(ToolView view) {
    if (_part.isEnded) return null;
    writeJson(_input, view.toJson());
    if (_part.call(toolCall, limit: _toolLimit) != ProgramCall.done) {
      return _gone(null);
    }
    final panel = readJson(_output) as Map?;
    return panel == null
        ? null
        : ToolPanel.fromJson(panel.cast(), (id, action, value) {
            _give(toolInputCall, [id, action, value], limit: _toolLimit);
            _orders.toolChanged();
          });
  }

  /// Tells the mod that its tool has closed.
  void toolClosed() => _give(toolClosedCall, null, limit: _toolLimit);

  /// Wakes the mod, which asked for it.
  void woken() => _give(wokenCall, null, limit: _toolLimit);

  /// Runs the last pass for a frame. Returns the size of its values in bytes,
  /// which are then in [frameValues], or 0 to show the frame as it is.
  int drawFrame(
    int renderer, {
    required bool displayValues,
    required double brightness,
    required double seconds,
  }) {
    _input.floats
      ..[frameRenderer] = renderer.toDouble()
      ..[frameDisplayValues] = displayValues ? 1 : 0
      ..[frameBrightness] = brightness
      ..[frameSeconds] = seconds;
    if (_part.step() != ProgramCall.done) return _gone(0);
    return _output.used;
  }

  /// The memory that holds the values of the last [drawFrame] at its start.
  Uint8List get frameValues => _output.bytes;

  // The drawings.

  /// The texts and shapes of the mod's drawings.
  final names = DrawnNames();
  final _writer = ValuesWriter();
  final _facts = Float64List(drawnFacts);
  final _missing = <String>{};

  /// The pictures of [_missing] that the mod does not know of yet.
  final _lately = <String>[];

  /// The state of the values that the mod has. A [ScreenSource] that saw another
  /// one writes its whole screen.
  int valuesVersion = 1;
  bool _anew = true;

  /// Tells the mod that the game's look has no picture [name].
  void missing(String name) {
    if (_missing.add(name)) _lately.add(name);
  }

  // alloc-cold: another look of the game
  /// Lets the mod take all pictures for there again.
  void picturesChanged() {
    _missing.clear();
    _lately.clear();
    _anew = true;
  }

  /// Draws the [screen] of the mod, by its place in [screens], from [source] into
  /// [into], which is empty when the mod threw or ended. Returns whether the mod
  /// drew it.
  bool draw(
    int screen,
    DrawnList into,
    ScreenSource source, {
    required double width,
    required double height,
    required bool pad,
    required double time,
  }) {
    if (_left || _part.isEnded) {
      into.clear();
      return false;
    }
    final anew = _anew || _writer.isFull || names.texts.length >= _mostNames;
    if (anew) {
      _anew = false;
      _writer.forget();
      names.clear();
      valuesVersion++;
      _lately
        ..clear()
        ..addAll(_missing);
    }
    _facts
      ..[drawnScreen] = screen.toDouble()
      ..[drawnAnew] = anew ? 1 : 0
      ..[drawnWidth] = width
      ..[drawnHeight] = height
      ..[drawnPad] = pad ? 1 : 0
      ..[drawnTime] = time;
    _writer.begin(_input, _facts);
    for (var i = 0; i < _lately.length; i++) {
      _writer.missing(_lately[i]);
    }
    _lately.clear();
    source.write(_writer, valuesVersion);
    _writer.end();
    if (_part.call(drawCall) != ProgramCall.done) {
      // The mod may not have read its input to the end.
      _anew = true;
      into.clear();
      return _gone(false);
    }
    try {
      into.take(_output, names);
      return true;
    } on FormatException catch (e) {
      _anew = true;
      _log?.call(e.message);
      return false;
    }
  }

  static const _mostNames = 2000;

  /// Ends the part.
  void leave() {
    if (_left) return;
    _left = true;
    _part.leave();
  }

  void _rowSet(String id, double value) => _give(rowSetCall, [id, value]);

  void _give(int number, Object? facts, {int limit = _limit}) {
    if (_part.isEnded) return;
    writeJson(_input, facts);
    if (_part.call(number, limit: limit) != ProgramCall.done) {
      return _gone(null);
    }
    final answer = readJson(_output)! as Map;
    // The orders may call the mod again.
    final pass = answer['lastPass'];
    if ('$pass' != _lastPassJson) {
      _lastPassJson = '$pass';
      _lastPass = pass == null ? null : LastPass.fromJson((pass as Map).cast());
      _orders.lastPassChanged();
    }
    final states = answer['states'];
    if ('$states' != _statesJson) {
      _statesJson = '$states';
      _states = states == null
          ? null
          : PipelineStates.fromJson((states as Map).cast());
      _orders.pipelineStatesChanged();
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
        case ['copy', final String text]:
          _orders.copyText(text);
        case ['look']:
          _orders.refreshLook();
        case ['wake', final int delay]:
          _orders.wakeAfter(Duration(milliseconds: delay));
      }
    }
  }

  bool _toldEnd = false;

  /// Takes the last pass and the states away when the mod has ended, and says so
  /// once.
  T _gone<T>(T nothing) {
    if (_part.endReason case final reason? when !_toldEnd) {
      _toldEnd = true;
      _orders.ended(reason);
    }
    if (_part.isEnded && _states != null) {
      _states = null;
      _statesJson = 'null';
      _orders.pipelineStatesChanged();
    }
    if (_part.isEnded && _lastPass != null) {
      _lastPass = null;
      _lastPassJson = 'null';
      _orders.lastPassChanged();
    }
    return nothing;
  }
}
