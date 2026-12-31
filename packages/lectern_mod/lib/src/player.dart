import 'dart:typed_data';

import 'display.dart';
import 'drawing/drawing.dart';
import 'drawing/screen_values.dart';
import 'last_pass.dart';
import 'mod_folders.dart';
import 'mod_part.dart';
import 'pipeline_states.dart';
import 'protocol.dart';
import 'rows.dart';
import 'tool.dart';

/// The options of the player, such as `Player - Brightness`. A mod stores its
/// own there too, under names that start with its title.
final class Options {
  Options._(this._orders);

  final List<Object?> _orders;
  Map<String, String> _all = const {};

  /// The value of the option [name], or null when the player did not set it.
  String? operator [](String name) => _all[name];

  /// Sets the option [name] to [value], or removes it for null. The change
  /// arrives with [Player.optionsChanged].
  void set(String name, String? value) => _orders.add(['set', name, value]);
}

/// An input of the player on a page of the mod.
final class PageInput {
  const PageInput(this.item, this.action, [this.value]);

  /// The action of Escape and of a pad's back button.
  static const back = 'back';

  /// The item and the name of the widget's event.
  final String item, action;

  /// The value of the event, such as a slider's, a number, a text or a bool,
  /// or null.
  final Object? value;
}

/// The part of a mod that works beside the game: its rows in the settings, its
/// use of the display and the last pass of each frame.
///
/// Lectern makes one for its window. Its methods run on Lectern's own thread
/// and in the order in which Lectern calls them. They have to return soon and
/// cannot wait for a future.
abstract class Player extends ModPart {
  final _orders = <Object?>[];
  late final options = Options._(_orders);

  /// The display as Lectern knows it now.
  Display display = const Display();

  final _frame = Frame();

  /// The rows of the last pages asked for, by their id.
  final _rows = <String, SettingRow>{};

  /// The parts of the last panel of the tool, by their id.
  final _parts = <String, ToolPart>{};

  /// The folders of the mod. They are there before the first call.
  late final ModFolders folders;

  /// Whether the mod may draw the last pass of a frame. Lectern has one place for
  /// it, which the mod that starts last gets.
  bool get drawsLast => false;

  /// How many of [pipelineStates] are made while Lectern makes them, or null. The
  /// rows show it.
  ({int done, int all})? preparing;

  /// The pipeline states that Lectern makes ahead of play, or null for none. It
  /// asks after each change.
  PipelineStates? get pipelineStates => null;

  /// Runs at the start of Lectern and after each change of an option.
  void optionsChanged() {}

  /// Runs after each change of [display].
  void displayChanged() {}

  /// The rows that the mod adds at the end of the settings' [tab], which is
  /// `controls`, `audio`, `display`, `graphics` or `gameplay`.
  List<SettingRow> settings(String tab) => const [];

  /// The mod's last pass, or null while Lectern shows the frames as they are.
  /// Lectern asks after each change and not for each frame.
  LastPass? get lastPass => null;

  /// Returns the values of the last pass for [frame], the bytes of its block,
  /// or null to show the frame as it is. It runs for each frame. Keep the list
  /// from frame to frame. [Options.set], [showRange] and [openPage] have no
  /// effect in it.
  Uint8List? drawFrame(Frame frame) => null;

  /// The names of the screens over the game that the mod draws itself, with
  /// [drawScreen]. Lectern asks once. The mod's Lua opens one with
  /// `PrismUI.Open` and fills it with `PrismUI.Set`, or its part `Game` does.
  List<String> get screens => const [];

  /// The screens of Lectern that the mod draws in their place, by their names in
  /// the guide with the one of [screens] that draws. Lectern gives it the values
  /// that the guide lists. A screen that throws gives the place back until the
  /// next episode.
  Map<String, String> get replaces => const {};

  /// The pictures of the game's look that a drawing uses, which Lectern loads
  /// ahead. It loads others at their first use, a few frames late.
  List<String> get pictures => const [];

  /// Draws the screen [name], one of [screens], from its [values]. It runs after
  /// each change of a value, of the window or of the device of the player, before
  /// the frame shows. Keep shapes, texts and lists from frame to frame.
  void drawScreen(String name, ScreenValues values, Drawing to) {}

  late final _screens = screens;
  // alloc: the values of a screen, once
  late final _values = [for (final _ in _screens) ScreenValues()];
  final _drawing = Drawing(), _drawnTexts = <String>[];

  void _draw() {
    final facts = input.floats;
    final n = facts[drawnScreen].toInt(), anew = facts[drawnAnew] != 0;
    final to = _drawing;
    if (anew) {
      missingOf(to).clear();
      _drawnTexts.clear();
      for (final v in _values) {
        v.forget();
      }
    }
    _values[n].take(
      facts,
      drawnFacts,
      texts: _drawnTexts,
      missing: missingOf(to),
    );
    to
      ..pixelWidth = facts[drawnWidth]
      ..pixelHeight = facts[drawnHeight]
      ..pad = facts[drawnPad] != 0
      ..time = facts[drawnTime];
    beginDrawing(to, output, anew: anew);
    drawScreen(_screens[n], _values[n], to);
    endDrawing(to, output);
  }

  /// Runs after the last frame of the renderer with this number.
  void rendererClosed(int renderer) {}

  /// Asks the window to show [range].
  void showRange(DisplayRange range) => _orders.add(['range', range.toJson()]);

  /// Opens the mod's page [name], whose widgets are in the mod's file
  /// `screens/<name>.rfwtxt`.
  void openPage(String name) => _orders.add(['open', name]);

  /// Closes the page that the player sees.
  void closePage() => _orders.add(['close']);

  /// The values of the page [name], by item and by key. The widgets read them
  /// as `data.<item>.<key>`. A value is a number, a text or a bool. Lectern
  /// asks when the page opens and after each of its inputs.
  Map<String, Map<String, Object>> page(String name) => const {};

  /// Takes an input of the page [name].
  void pageInput(String name, PageInput input) {}

  /// The name of the mod's tool, or null for a mod without one. Developers open
  /// it beside the running game.
  String? get toolTitle => null;

  /// The tool while the game shows [view], or null for none. Lectern asks when it
  /// opens the tool, after each input and when the game shows something else.
  ToolPanel? tool(ToolView view) => null;

  /// Runs as the tool closes.
  void toolClosed() {}

  /// Puts [text] on the clipboard.
  void copyText(String text) => _orders.add(['copy', text]);

  /// Lets the part `Look` of the mod take its options again, for a look that
  /// reads its files then.
  void refreshLook() => _orders.add(['look']);

  /// Asks for a call of [woken] after [delay]. No timer and no future of a mod
  /// runs in this part.
  void wakeAfter(Duration delay) => _orders.add(['wake', delay.inMilliseconds]);

  /// Runs once after [wakeAfter].
  void woken() {}

  @override
  void runStep() {
    final facts = input.floats;
    final frame = _frame
      ..renderer = facts[frameRenderer].toInt()
      ..displayValues = facts[frameDisplayValues] != 0
      ..brightness = facts[frameBrightness]
      ..seconds = facts[frameSeconds];
    final values = drawFrame(frame);
    if (values == null) {
      output.used = 0;
      return;
    }
    output
      ..bytes.setRange(0, values.length, values)
      ..used = values.length;
  }

  @override
  int runCall(int number) {
    // The orders of a call that threw are dropped.
    _orders.clear();
    switch (number) {
      case optionsCall:
        options._all = (readJson(input)! as Map).cast();
        optionsChanged();
      case displayCall:
        display = Display.fromJson((readJson(input)! as Map).cast());
        displayChanged();
      case aboutCall:
        folders = ModFolders.fromJson((readJson(input)! as Map).cast());
        writeJson(output, {
          'drawsLast': drawsLast,
          'screens': _screens,
          'replaces': replaces,
          'pictures': pictures,
          'tool': toolTitle,
        });
        return 0;
      case drawCall:
        _draw();
        return 0;
      case rowsCall:
        final [tab as String, done as int?, all as int?] =
            readJson(input)! as List;
        preparing = done == null || all == null ? null : (done: done, all: all);
        final rows = settings(tab);
        for (final row in rows) {
          _rows[row.id] = row;
        }
        writeJson(output, [for (final row in rows) row.toJson()]);
        return 0;
      case rowSetCall:
        final [id as String, value as num] = readJson(input)! as List;
        final row = _rows[id];
        if (row == null) throw StateError('No row $id was shown.');
        row.set(value.toDouble());
      case pageCall:
        writeJson(output, page(readJson(input)! as String));
        return 0;
      case pageInputCall:
        final [name as String, item as String, action as String, value] =
            readJson(input)! as List;
        pageInput(name, PageInput(item, action, value));
      case toolCall:
        final view = ToolView.fromJson((readJson(input)! as Map).cast());
        final panel = tool(view);
        _parts.clear();
        for (final part in panel?.parts ?? const <ToolPart>[]) {
          if (_parts.containsKey(part.id)) {
            throw StateError('The tool has two parts with the id ${part.id}.');
          }
          _parts[part.id] = part;
        }
        writeJson(output, panel?.toJson());
        return 0;
      case toolInputCall:
        final [id as String, action as String, value] =
            readJson(input)! as List;
        final part = _parts[id];
        if (part == null) throw StateError('The tool has no part $id.');
        part.take(action, value);
      case toolClosedCall:
        _parts.clear();
        toolClosed();
      case wokenCall:
        woken();
      case rendererClosedCall:
        rendererClosed(readJson(input)! as int);
      default:
        return super.runCall(number);
    }
    writeJson(output, {
      'orders': _orders,
      'lastPass': lastPass?.toJson(),
      'states': pipelineStates?.toJson(),
    });
    return 0;
  }
}
