import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/launch/launcher_settings.dart';
import 'package:mcsm_player/src/app/menu/window_mode_row.dart';
import 'package:mcsm_player/src/app/platform/window_host.dart';
import 'package:mcsm_player/src/app/platform/window_mode.dart';

/// A window that records the calls and keeps a place and a fullscreen
/// state, which the OS reports at once.
final class _Window implements WindowHost {
  final calls = <String>[];
  Rect place = const Rect.fromLTWH(10, 10, 1280, 720);
  bool full = false;
  void Function(bool)? onFull;
  void Function()? onMoved;

  @override
  Future<void> start({
    required void Function(bool fullScreen) onFullScreen,
    required void Function() onMoved,
  }) async {
    onFull = onFullScreen;
    this.onMoved = onMoved;
  }

  @override
  Future<Rect> bounds() async => place;

  @override
  Future<void> setBounds(Rect r) async {
    calls.add('bounds ${r.left},${r.top} ${r.width}x${r.height}');
    place = r;
  }

  @override
  Future<bool> isFullScreen() async => full;

  @override
  Future<void> setFullScreen(bool on) async {
    calls.add('fullscreen $on');
    full = on;
    onFull?.call(on);
  }

  @override
  Future<void> setFramed(bool framed) async => calls.add('framed $framed');

  @override
  Future<void> cover(bool on) async => calls.add('cover $on');
}

/// A window whose frame adds 14 pixels to each size that it is given, as a
/// GTK window did after it started maximized.
final class _Grown extends _Window {
  @override
  Future<void> setBounds(Rect r) async {
    calls.add('bounds ${r.left},${r.top} ${r.width}x${r.height}');
    place = Rect.fromLTWH(r.left, r.top, r.width + 14, r.height + 14);
  }
}

void main() {
  late Directory tmp;
  late LauncherSettings settings;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('window_mode');
    settings = LauncherSettings('${tmp.path}/launcher.json');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<void> settle(WindowModes m) => m.set(m.mode);

  test('a saved mode is read by its id, Windowed without one', () {
    expect(WindowMode.fromId(null), WindowMode.windowed);
    expect(WindowMode.fromId('borderless'), WindowMode.borderless);
    expect(WindowMode.fromId('fullscreen'), WindowMode.fullscreen);
    expect(WindowMode.fromId('wide'), WindowMode.windowed);
  });

  testWidgets('the start applies the saved mode', (tester) async {
    settings.windowMode = 'fullscreen';
    final w = _Window();
    final m = WindowModes(w);
    await m.start(settings);
    expect(m.active, isTrue);
    expect(m.mode, WindowMode.fullscreen);
    expect(w.calls, ['fullscreen true']);
  });

  testWidgets('Windowed at the start opens at the last windowed place', (
    tester,
  ) async {
    settings.windowBounds = [40, 50, 1600, 900];
    final w = _Window();
    await WindowModes(w).start(settings);
    expect(w.calls, ['bounds 40.0,50.0 1600.0x900.0']);
  });

  testWidgets('each change is kept and leaves the old mode before the new '
      'one, and Windowed comes back where it was', (tester) async {
    final w = _Window()..place = const Rect.fromLTWH(100, 80, 1440, 810);
    final m = WindowModes(w);
    await m.start(settings);
    await m.set(WindowMode.borderless);
    expect(settings.windowMode, 'borderless');
    expect(settings.windowBounds, [100, 80, 1440, 810]);
    expect(w.calls, ['framed false', 'cover true']);
    w.calls.clear();
    w.place = const Rect.fromLTWH(0, 0, 2560, 1440);
    await m.set(WindowMode.fullscreen);
    expect(w.calls, ['cover false', 'framed true', 'fullscreen true']);
    w.calls.clear();
    await m.set(WindowMode.windowed);
    expect(settings.windowMode, 'windowed');
    expect(w.calls, ['fullscreen false', 'bounds 100.0,80.0 1440.0x810.0']);
  });

  testWidgets('a window that comes back larger than its place is resized '
      'by the difference', (tester) async {
    settings.windowBounds = [26, 23, 1280, 720];
    final w = _Grown();
    await WindowModes(w).start(settings);
    expect(w.calls, [
      'bounds 26.0,23.0 1280.0x720.0',
      'bounds 26.0,23.0 1266.0x706.0',
    ]);
    expect(w.place.size, const Size(1280, 720));
  });

  testWidgets('a window a few pixels off its place keeps the saved place, '
      'a moved one keeps its own', (tester) async {
    settings.windowBounds = [26, 23, 1280, 720];
    final w = _Window();
    final m = WindowModes(w);
    await m.start(settings);
    w.place = const Rect.fromLTWH(26, 23, 1278, 718);
    await m.set(WindowMode.fullscreen);
    expect(settings.windowBounds, [26, 23, 1280, 720]);
    await m.set(WindowMode.windowed);
    w.place = const Rect.fromLTWH(300, 200, 1000, 600);
    await m.set(WindowMode.borderless);
    expect(settings.windowBounds, [300, 200, 1000, 600]);
  });

  testWidgets('a fullscreen change of the OS is kept as the mode', (
    tester,
  ) async {
    final w = _Window();
    final m = WindowModes(w);
    await m.start(settings);
    w.full = true;
    w.onFull!(true);
    expect(m.mode, WindowMode.fullscreen);
    expect(settings.windowMode, 'fullscreen');
    w.full = false;
    w.onFull!(false);
    await settle(m);
    expect(m.mode, WindowMode.windowed);
    expect(settings.windowMode, 'windowed');
  });

  testWidgets('a move in Windowed keeps the place a moment later', (
    tester,
  ) async {
    final w = _Window();
    await WindowModes(w).start(settings);
    w.place = const Rect.fromLTWH(300, 200, 1000, 600);
    w.onMoved!();
    await tester.pump(const Duration(milliseconds: 600));
    expect(settings.windowBounds, [300, 200, 1000, 600]);
  });

  testWidgets('Alt+Enter switches between Windowed and the last full '
      'screen mode, and the game receives none of its keys', (tester) async {
    final w = _Window();
    final m = WindowModes(w);
    await m.start(settings);
    const enter = KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.enter,
      logicalKey: LogicalKeyboardKey.enter,
      timeStamp: Duration.zero,
    );
    const up = KeyUpEvent(
      physicalKey: PhysicalKeyboardKey.enter,
      logicalKey: LogicalKeyboardKey.enter,
      timeStamp: Duration.zero,
    );
    expect(m.altEnter(enter), isFalse);
    await simulateKeyDownEvent(LogicalKeyboardKey.altLeft);
    expect(m.altEnter(enter), isTrue);
    await settle(m);
    expect(m.mode, WindowMode.fullscreen);
    expect(m.altEnter(up), isTrue);
    await m.set(WindowMode.borderless);
    expect(m.altEnter(enter), isTrue);
    expect(m.altEnter(up), isTrue);
    await settle(m);
    expect(m.mode, WindowMode.windowed);
    expect(m.altEnter(enter), isTrue);
    await settle(m);
    expect(m.mode, WindowMode.borderless);
    await simulateKeyUpEvent(LogicalKeyboardKey.altLeft);
  });

  testWidgets('Alt+Enter reaches the modes before the focused widget, '
      'which does not receive its Enter', (tester) async {
    final seen = <LogicalKeyboardKey>[];
    await tester.pumpWidget(
      Focus(
        autofocus: true,
        onKeyEvent: (_, e) {
          seen.add(e.logicalKey);
          return KeyEventResult.handled;
        },
        child: const SizedBox(),
      ),
    );
    final m = WindowModes(_Window());
    await m.start(settings, altEnter: true);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await settle(m);
    expect(m.mode, WindowMode.fullscreen);
    expect(seen, [LogicalKeyboardKey.altLeft, LogicalKeyboardKey.altLeft]);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(m.mode, WindowMode.fullscreen);
    expect(seen.last, LogicalKeyboardKey.enter);
  });

  testWidgets("the game's Windowed toggle switches the mode after its first "
      'value', (tester) async {
    final w = _Window();
    final m = WindowModes(w);
    await m.start(settings);
    bool? pref = false;
    m.watchGame(() => pref);
    await tester.pump(const Duration(milliseconds: 300));
    expect(m.mode, WindowMode.windowed);
    pref = true;
    await tester.pump(const Duration(milliseconds: 300));
    pref = false;
    await tester.pump(const Duration(milliseconds: 300));
    await settle(m);
    expect(m.mode, WindowMode.fullscreen);
    pref = true;
    await tester.pump(const Duration(milliseconds: 300));
    await settle(m);
    expect(m.mode, WindowMode.windowed);
    m.watchGame(null);
  });

  test('without a start the modes leave the window alone', () async {
    final w = _Window();
    final m = WindowModes(w);
    await m.set(WindowMode.fullscreen);
    expect(m.mode, WindowMode.windowed);
    expect(w.calls, isEmpty);
    expect(windowModeRow(m).disabled, isNotNull);
  });

  testWidgets('the row picks the mode and the game pref follows it', (
    tester,
  ) async {
    final m = WindowModes(_Window());
    await m.start(settings);
    final row = windowModeRow(m);
    expect(row.label, 'Window Mode');
    expect(row.values, ['Windowed', 'Borderless', 'Fullscreen']);
    expect(row.index, 0);
    expect(row.disabled, isNull);
    final writes = <String, Object>{};
    void setPref(String k, Object v) => writes[k] = v;
    syncWindowedPref(m, true, setPref);
    expect(writes, isEmpty);
    syncWindowedPref(m, null, setPref);
    expect(writes, {windowedPref: true});
    row.onChanged(2);
    await settle(m);
    expect(windowModeRow(m).index, 2);
    syncWindowedPref(m, true, setPref);
    expect(writes, {windowedPref: false});
  });

  test('the description says what each mode does on each system', () {
    for (final os in ['macos', 'windows', 'linux']) {
      final d = windowModeDescription(os: os);
      expect(d, contains('Borderless'));
      expect(d, contains('Fullscreen'));
      expect(d, endsWith('Windowed by default.'));
      expect(d.contains('Alt+Enter'), os != 'macos');
    }
  });
}
