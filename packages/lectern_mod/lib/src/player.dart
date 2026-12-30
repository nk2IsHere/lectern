import 'dart:typed_data';

import 'package:prismarine_programs/program.dart';

import 'display.dart';
import 'last_pass.dart';
import 'protocol.dart';
import 'rows.dart';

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

/// The part of a mod that works beside the game: its rows in the settings, its
/// use of the display and the last pass of each frame.
///
/// Lectern makes one for its window. Its methods run on Lectern's own thread
/// and in the order in which Lectern calls them. They have to return soon and
/// cannot wait for a future.
abstract class Player extends ProgramPart {
  final _orders = <Object?>[];
  late final options = Options._(_orders);

  /// The display as Lectern knows it now.
  Display display = const Display();

  final _frame = Frame();

  /// The rows of the last pages asked for, by their id.
  final _rows = <String, SettingRow>{};

  /// Runs at the start of Lectern and after each change of an option.
  void optionsChanged() {}

  /// Runs after each change of [display].
  void displayChanged() {}

  /// The rows that the mod adds at the end of the settings' [tab], such as
  /// `display` or `graphics`.
  List<SettingRow> settings(String tab) => const [];

  /// The mod's last pass, or null while Lectern shows the frames as they are.
  /// Lectern asks after each change and not for each frame.
  LastPass? get lastPass => null;

  /// Returns the values of the last pass for [frame], the bytes of its block,
  /// or null to show the frame as it is. It runs for each frame. Keep the list
  /// from frame to frame. [Options.set], [showRange] and [openPage] have no
  /// effect in it.
  Uint8List? drawFrame(Frame frame) => null;

  /// Runs after the last frame of the renderer with this number.
  void rendererClosed(int renderer) {}

  /// Asks the window to show [range].
  void showRange(DisplayRange range) => _orders.add(['range', range.toJson()]);

  /// Opens the mod's page [name].
  void openPage(String name) => _orders.add(['open', name]);

  @override
  void step() {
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
  int call(int number) {
    // The orders of a call that threw are dropped.
    _orders.clear();
    switch (number) {
      case optionsCall:
        options._all = (readJson(input)! as Map).cast();
        optionsChanged();
      case displayCall:
        display = Display.fromJson((readJson(input)! as Map).cast());
        displayChanged();
      case rowsCall:
        final rows = settings(readJson(input)! as String);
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
      case rendererClosedCall:
        rendererClosed(readJson(input)! as int);
      default:
        return super.call(number);
    }
    writeJson(output, {'orders': _orders, 'lastPass': lastPass?.toJson()});
    return 0;
  }
}
