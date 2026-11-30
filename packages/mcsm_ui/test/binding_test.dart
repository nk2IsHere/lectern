import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

import 'shots.dart';

/// A Controls tab of two binding rows, a key row and a pad row, each new
/// input kept in [slots].
class _Harness extends StatefulWidget {
  const _Harness();

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  final slots = <String, List<UiInput?>>{
    'run': [UiInput.key(LogicalKeyboardKey.shiftLeft.keyId), null],
    'jump': [UiInput.key(LogicalKeyboardKey.space.keyId), null],
    'a': [const UiInput.pad(0)],
  };

  UiBindResult bind(String id, int slot, UiInput? input) {
    if (input?.code == LogicalKeyboardKey.f1.keyId) {
      return const UiBindResult('F1 is the player\'s.', refused: true);
    }
    setState(() => slots[id]![slot] = input);
    return UiBindResult('bound', moved: id == 'run' ? 'jump' : null);
  }

  static final own = <String, List<UiInput?>>{
    'run': [UiInput.key(LogicalKeyboardKey.shiftLeft.keyId), null],
    'jump': [UiInput.key(LogicalKeyboardKey.space.keyId), null],
    'a': [const UiInput.pad(0)],
  };

  UiSettingBinding row(String id, {bool pad = false}) => UiSettingBinding(
    id,
    id,
    slots: slots[id]!,
    pad: pad,
    onBind: (s, i) => bind(id, s, i),
    defaults: own[id],
    onReset: () {
      setState(() => slots[id] = [...own[id]!]);
      return UiBindResult('$id has its default again.');
    },
    description: 'The $id action.',
    example: (_) => UiBindingsOverview([
      for (final r in ['run', 'jump']) row(r),
    ], focus: id),
  );

  @override
  Widget build(BuildContext context) => UiView(
    background: const ColoredBox(color: Color(0xFF203040)),
    child: UiSettingsScreen(
      UiSettingsPage(
        path: const ['Main Menu', 'Settings'],
        tab: 0,
        onTab: (_) {},
        onBack: () {},
        tabs: [
          UiSettingsTab('controls', 'Controls', [
            const UiSettingHeading('keys', 'Keyboard and Mouse'),
            row('run'),
            row('jump'),
            const UiSettingHeading('pads', 'Controller'),
            row('a', pad: true),
          ]),
        ],
      ),
    ),
  );
}

void main() {
  testWidgets('a binding row takes a key, a mouse button and a pad button', (
    tester,
  ) async {
    final root = seasonTwo();
    final kit = root == null ? UiKit.empty() : await loadKit(tester, root);
    await shoot(tester, kit, 'binding_rows', const _Harness());
    final h = tester.state<_HarnessState>(find.byType(_Harness));
    Future<void> key(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pump(const Duration(milliseconds: 200));
    }

    // The heading takes no focus: the first row has it. Right moves to the
    // second slot, Enter waits for its key and Ctrl is bound there.
    await key(LogicalKeyboardKey.arrowRight);
    await key(LogicalKeyboardKey.enter);
    await shootAgain(tester, 'binding_waiting');
    await key(LogicalKeyboardKey.controlLeft);
    expect(
      h.slots['run']![1],
      UiInput.key(LogicalKeyboardKey.controlLeft.keyId),
    );
    await shootAgain(tester, 'binding_note');
    // Escape cancels a wait, a player's key is refused, Delete clears.
    await key(LogicalKeyboardKey.enter);
    await key(LogicalKeyboardKey.escape);
    expect(h.slots['run']![1], isNotNull);
    await key(LogicalKeyboardKey.enter);
    await key(LogicalKeyboardKey.f1);
    expect(h.slots['run']![1], isNotNull);
    await key(LogicalKeyboardKey.delete);
    expect(h.slots['run']![1], isNull);

    // A click on a slot waits for the next mouse button.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await tester.pump(const Duration(milliseconds: 100));
    final cells = find.byType(UiBindingCells);
    final cell = tester.getTopLeft(cells.at(1)) + const Offset(20, 20);
    await mouse.moveTo(cell);
    await mouse.down(cell);
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tapAt(cell, buttons: kSecondaryButton);
    await tester.pump(const Duration(milliseconds: 200));
    expect(h.slots['jump']![0], const UiInput.mouse(kSecondaryButton));
    await mouse.removePointer();

    // A pad row waits for a pad's button.
    await key(LogicalKeyboardKey.arrowDown);
    await key(LogicalKeyboardKey.enter);
    final pad = UiPadNavigator();
    const frame = Duration(milliseconds: 16);
    pad
      ..update(const UiPadButtons(raw: 1 << 3), frame)
      ..update(const UiPadButtons(), frame);
    await tester.pump(const Duration(milliseconds: 200));
    expect(h.slots['a']![0], const UiInput.pad(3));
    expect(UiPadNavigator.capture, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a changed binding row offers its default, by a click or R', (
    tester,
  ) async {
    final root = seasonTwo();
    final kit = root == null ? UiKit.empty() : await loadKit(tester, root);
    await shoot(tester, kit, 'binding_reset', const _Harness());
    final h = tester.state<_HarnessState>(find.byType(_Harness));
    Future<void> key(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pump(const Duration(milliseconds: 200));
    }

    final reset = find.byWidgetPredicate(
      (w) => w is UiStoneButton && w.label == 'Default',
    );
    expect(reset, findsNothing);
    // Delete clears the first slot of run, which shows the control.
    await key(LogicalKeyboardKey.delete);
    expect(h.slots['run']![0], isNull);
    expect(reset, findsOneWidget);
    await shootAgain(tester, 'binding_reset_offered');
    await tester.tap(reset);
    await tester.pump(const Duration(milliseconds: 300));
    expect(h.slots['run']![0], _HarnessState.own['run']![0]);
    expect(reset, findsNothing);
    // R gives the focused row its default.
    await key(LogicalKeyboardKey.delete);
    await key(LogicalKeyboardKey.keyR);
    expect(h.slots['run']![0], _HarnessState.own['run']![0]);
    expect(tester.takeException(), isNull);
  });
}
