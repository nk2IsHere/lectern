// A mod's part beside the game in the places of the player where it takes part:
// the settings' rows, its pages, the last pass of a frame and the display.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart' show Listenable, Widget;
import 'package:lectern_mod/host.dart';
import 'package:mcsm_look/mcsm_look.dart' show RenderPrefs;
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_render/prismarine_render.dart' show PresentProgram;

import '../tools/tool_panel.dart';
import 'mod_states.dart';
import 'window_display.dart';

/// The [PlayerHost] of the mod [id] as the renderer's last pass and as an
/// extension of the settings.
final class ModPlayer extends UiSettingsExtension
    with ChangeNotifier
    implements FrameOutput, PlayerOrders, ToolSource {
  /// Makes the part of the mod in [folder] with [join]. [window] gets the ranges
  /// that it asks for. [states] makes its pipeline states.
  ModPlayer(
    this.id,
    PlayerHost Function(PlayerOrders orders) join, {
    required this.folder,
    required this.window,
    this.screens,
    void Function(String line)? log,
    ModStates? states,
  }) : _states = states ?? ModStates.shared {
    _host = join(this);
    window.listen(this, onDisplay: _host.display, onShown: refresh);
    _host.display(window.display);
    UiScreens.register({
      for (final (i, name) in _host.screens.indexed)
        '$id.$name': (c) => DrawnScreen(c, id: id, mod: _host, index: i),
    }, textures: _host.pictures);
    _replace(log);
  }

  /// Puts the mod's screens in the place of the game's that they replace.
  void _replace(void Function(String line)? log) {
    final taken = <String, String>{};
    for (final MapEntry(key: name, value: screen) in _host.replaces.entries) {
      final what = UiReplaceables.all[name];
      final problem = what == null
          ? 'Lectern has no such screen'
          : what.press != null
          ? 'it has buttons, which a drawing has not'
          : !_host.screens.contains(screen)
          ? 'the mod draws no screen $screen'
          : null;
      if (problem == null) {
        taken[name] = screen;
      } else {
        log?.call('mod $id: it cannot replace $name, $problem');
      }
    }
    if (taken.isNotEmpty) DrawnStandIns.register(DrawnStandIn(id, taken));
  }

  final String folder;
  final ModStates _states;

  final String id;

  /// The mod's screen files, or null for a mod without pages.
  final ModScreens? screens;

  late final PlayerHost _host;

  /// The display and the range of the window.
  final WindowDisplay window;

  /// The options of the place that asked for rows or a page last.
  UiOptions? _options;

  bool _asked = false;
  int _renderers = 0;

  /// The start of the ids of the mod's pages in the menus.
  String get _pages => 'mod:$id:';

  /// Whether the mod may draw the last pass of a frame.
  bool get drawsLast => _host.drawsLast;

  /// The reason that the part ended, or null while it runs.
  String? get endReason => _host.endReason;

  /// Called with the reason when the part ends by itself.
  void Function(String reason)? onEnd;

  /// Ends the part and takes it out of the renderer and the settings.
  void leave() {
    FrameOutputs.unregister(this);
    UiSettingsExtensions.unregister(this);
    DrawnStandIns.unregister(id);
    for (final name in _host.screens) {
      UiScreens.unregister('$id.$name');
    }
    window.leave(this);
    _wake?.cancel();
    _states.wish(id, folder, null);
    _host.leave();
  }

  /// Lets the renderers take the render options again.
  void refresh() => notifyListeners();

  // The settings.

  @override
  void optionsChanged(Map<String, String> prefs) {
    if (!_asked) {
      _asked = true;
      window.start();
    }
    _host.options(prefs);
  }

  @override
  List<UiSetting> rows(String tab, UiOptions options) {
    _options = options;
    return [
      for (final row in _host.settings(tab, preparing: _states.progressOf(id)))
        switch (row) {
          ChoiceRow() => UiSettingChoice(
            row.id,
            row.label,
            description: row.description,
            values: row.values,
            index: row.index,
            defaultIndex: row.defaultIndex,
            onChanged: row.onChanged,
          ),
          SliderRow() => UiSettingSlider(
            row.id,
            row.label,
            description: row.description,
            value: row.value,
            step: row.step,
            text: row.text,
            defaultValue: row.defaultValue,
            onChanged: row.onChanged,
          ),
          ButtonRow() => UiSettingButton(
            row.id,
            row.label,
            description: row.description,
            action: row.action,
            onPressed: row.onPressed,
          ),
        },
    ];
  }

  @override
  Widget? page(String page, UiOptions options) {
    if (!page.startsWith(_pages)) return null;
    final name = page.substring(_pages.length);
    final screen = screens?.screens['$id.$name'];
    if (screen == null) return null;
    _options = options;
    return ModPage(
      screens: screens!,
      screen: screen,
      values: () => _host.page(name),
      input: (item, action, value) =>
          _host.pageInput(name, PageInput(item, action, value)),
      changes: this,
    );
  }

  // The orders of the mod.

  @override
  void setOption(String name, String? value) => _options?.setPref(name, value);

  @override
  void openPage(String name) => _options?.open('$_pages$name');

  @override
  void closePage() => _options?.back();

  @override
  void showRange(DisplayRange range) => unawaited(window.show(this, range));

  @override
  void lastPassChanged() => notifyListeners();

  @override
  void ended(String reason) => onEnd?.call(reason);

  @override
  void pipelineStatesChanged() =>
      _states.wish(id, folder, _host.pipelineStates);

  // The tool.

  final _tool = _Signal();
  UiToolHost? _toolHost;
  Timer? _wake;

  @override
  String get toolTitle => _host.toolTitle ?? '';

  @override
  Widget? tool(UiToolHost host) => _host.toolTitle == null || _host.isEnded
      ? null
      : ToolPanelView(host: host, source: this);

  @override
  Listenable get toolChanges => _tool;

  @override
  ToolPanel? toolFor(ToolView view, UiToolHost host) {
    _toolHost = host;
    _options = host.options;
    return _host.tool(view);
  }

  @override
  void toolClosed() {
    _host.toolClosed();
    _toolHost = null;
    _wake?.cancel();
  }

  @override
  void toolChanged() => _tool.notify();

  @override
  void copyText(String text) =>
      unawaited(Clipboard.setData(ClipboardData(text: text)));

  @override
  void refreshLook() => _toolHost?.refreshLook();

  @override
  void wakeAfter(Duration delay) {
    _wake?.cancel();
    _wake = Timer(delay, _host.woken);
  }

  // The last pass.

  @override
  bool get active => _host.lastPass != null;

  @override
  double get peak => _host.lastPass?.peak ?? 1;

  @override
  Map<String, String> renderPrefs(Map<String, String> prefs) {
    final all = switch (_host.lastPass) {
      null => prefs,
      final pass => {...prefs, ...pass.look},
    };
    _extended = RenderPrefs.fromPrefs(all).extendedRange;
    return all;
  }

  /// Whether the frames keep the range above white. Season Two's hold linear
  /// light then and display values otherwise.
  bool _extended = false;

  @override
  FrameOutputRenderer open({required bool displayValues}) =>
      _LastPass(this, _renderers++, displayValues: displayValues);
}

final class _Signal extends ChangeNotifier {
  void notify() => notifyListeners();
}

/// The mod's last pass in one renderer.
final class _LastPass extends FrameOutputRenderer {
  _LastPass(this._mod, this._renderer, {required this.displayValues});

  final ModPlayer _mod;
  final int _renderer;
  final bool displayValues;

  /// The time since the frame before.
  final _clock = Stopwatch();

  PresentProgram? _program;

  @override
  PresentProgram? next(double brightness) {
    final host = _mod._host;
    final seconds = _clock.elapsedMicroseconds / 1e6;
    _clock
      ..reset()
      ..start();
    final size = host.drawFrame(
      _renderer,
      displayValues: displayValues || !_mod._extended,
      brightness: brightness,
      seconds: seconds,
    );
    final pass = host.lastPass;
    if (size == 0 || pass == null) return null;
    final id = '${_mod.id}:${pass.program}';
    var program = _program;
    if (program == null ||
        program.pixel != id ||
        program.values.length != size) {
      program = _make(id, pass.block, size);
    }
    program.values.setRange(0, size, host.frameValues);
    return program;
  }

  // alloc-cold: the first frame and a change of the mod's pass
  PresentProgram _make(String id, String block, int size) =>
      _program = PresentProgram(
        vertex: 'Frame/output.vert',
        pixel: id,
        block: block,
        values: Uint8List(size),
      );

  @override
  void close() => _mod._host.rendererClosed(_renderer);
}
