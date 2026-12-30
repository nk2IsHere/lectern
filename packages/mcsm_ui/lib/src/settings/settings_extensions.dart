// The extension point of the player's settings. A build-time mod registers a
// UiSettingsExtension, which adds rows to the settings' tabs and pages of its
// own to the main menu, and receives the player's options as they change.
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

import 'settings_data.dart';

/// The player's own options as a mod's rows and pages read and set them.
abstract class UiOptions {
  /// The player's render options, such as `Player - Brightness`.
  Map<String, String> get prefs;

  /// Sets the option [key] to [value], or removes it for null.
  void setPref(String key, String? value);

  /// Opens the menu's page [page], which [UiSettingsExtension.page] builds.
  void open(String page);

  /// Closes the page shown.
  void back();
}

/// A step through the running game that a tool can ask for. A step by scenes
/// goes along the episode's own list of them. [ahead] goes on by 10 seconds and
/// [farAhead] by a minute.
enum UiJump { lastScene, lastCut, nextCut, ahead, farAhead, nextScene }

/// The way through the running game for a tool.
abstract class UiJumps {
  /// Tells of each change of the fields below.
  Listenable get changes;

  /// The names of the episode's scenes in the order of the story, or null while
  /// they are read.
  List<String>? get scenes;

  /// The place of the scene on the screen in [scenes], or null.
  int? get at;

  /// What the player is doing for the last jump, or null when it is done.
  String? get busy;

  /// Why the last jump ended early, or null.
  String? get note;

  /// Goes one step.
  void jump(UiJump step);

  /// Starts the episode at the scene [i] of [scenes].
  void start(int i);
}

/// The running game as a mod's tool beside it sees it.
abstract class UiToolHost {
  /// The 3D scene on the screen without its `.scene`, or null.
  ValueListenable<String?> get scene;

  /// The shot of that scene on the screen, or null before the first one.
  ValueListenable<UiShot?> get shot;

  /// The entry of the look's files whose values the frame has, such as a case
  /// of its scene, or null for those of the scene itself.
  ValueListenable<String?> get lookEntry;

  /// Whether the scenes of this game hold display values and baked light.
  bool get displayValues;

  /// The options of the run.
  UiOptions get options;

  /// Whether the developer tools hold the game, also by their key.
  ValueListenable<bool> get held;

  /// Holds the game, or lets it go on.
  void hold(bool on);

  /// Makes every builder of frames take the options again, for a look that
  /// reads its files then.
  void refreshLook();

  /// The way through the game.
  UiJumps get jumps;

  /// Closes the tool.
  void close();
}

/// A build-time mod's part of the player's settings.
abstract class UiSettingsExtension {
  /// Returns the rows that the mod adds at the end of the tab [tab], such as
  /// `display`.
  List<UiSetting> rows(String tab, UiOptions options) => const [];

  /// Returns the page [page] of the mod, or null for a page it does not own.
  Widget? page(String page, UiOptions options) => null;

  /// Returns the mod's tool, which developers open beside the running game, or
  /// null for a mod without one.
  Widget? tool(UiToolHost host) => null;

  /// The name of that tool beside others.
  String get toolTitle => '';

  /// Takes the player's render options at the start of the player and after
  /// each change.
  void optionsChanged(Map<String, String> prefs) {}
}

/// The settings extensions registered in this isolate, in their order of
/// registration.
abstract final class UiSettingsExtensions {
  static final _all = <UiSettingsExtension>[];

  /// The options as they were given last, or null before the first time.
  static Map<String, String>? _prefs;

  /// Registers [e] once in this isolate. One that comes while the player runs
  /// gets the options at once.
  static void register(UiSettingsExtension e) {
    if (_all.contains(e)) return;
    _all.add(e);
    if (_prefs case final prefs?) e.optionsChanged(prefs);
  }

  /// Takes [e] away again.
  static void unregister(UiSettingsExtension e) => _all.remove(e);

  /// Returns the rows of every extension for the tab [tab].
  static List<UiSetting> rowsOf(String tab, UiOptions options) => [
    for (final e in _all) ...e.rows(tab, options),
  ];

  /// Returns the page [page] of the extension that owns it, or null.
  static Widget? pageOf(String page, UiOptions options) {
    for (final e in _all) {
      if (e.page(page, options) case final w?) return w;
    }
    return null;
  }

  /// Returns the tools of all extensions.
  static List<UiTool> toolsOf(UiToolHost host) => [
    for (final e in _all)
      if (e.tool(host) case final view?) (title: e.toolTitle, view: view),
  ];

  /// Gives every extension the player's render options [prefs].
  static void optionsChanged(Map<String, String> prefs) {
    _prefs = prefs;
    for (final e in _all) {
      e.optionsChanged(prefs);
    }
  }

  /// Removes every extension, for a test that runs without them.
  static void clear() {
    _all.clear();
    _prefs = null;
  }
}

/// A tool beside the running game with its name.
typedef UiTool = ({String title, Widget view});

/// The start of the shot on the screen, the camera's agent with its place and
/// the direction in which it looked at the last cut, `x y z` each in the game's
/// world.
typedef UiShot = ({String camera, List<double> at, List<double> toward});
