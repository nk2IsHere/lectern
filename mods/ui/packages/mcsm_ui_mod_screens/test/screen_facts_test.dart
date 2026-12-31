import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_ui_mod_screens/mcsm_ui_mod_screens.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

/// The facts that the screens of mods get. The guide for mods lists them.
/// A key that goes or changes its meaning breaks the mods that read it.
void main() {
  registerUiModScreens();

  /// The facts of the screen [name] of [m], null while it shows nothing.
  Map<String, Map<String, Object>>? facts(String name, UiModel m) {
    final ui = UiReplica()..apply(m.takeDelta()!);
    final what = UiReplaceables.all[name]!;
    final out = <String, Map<String, Object>>{};
    var shows = false;
    for (final n in what.models) {
      final from = ui.screens[n];
      if (from == null || !from.open) continue;
      if (what.facts(
        UiScreenContext(from, (_) {}),
        (item, key, value) => (out[item] ??= {})[key] = value,
      )) {
        shows = true;
      }
    }
    return shows ? out : null;
  }

  UiModel model(String screen, Map<String, Map<String, Object>> items) {
    final m = UiModel()..open(screen);
    for (final MapEntry(key: item, value: values) in items.entries) {
      for (final MapEntry(:key, :value) in values.entries) {
        m.set(screen, item, key, value);
      }
    }
    return m;
  }

  test('the screens that a mod can replace', () {
    expect(UiReplaceables.all.keys, [
      'subtitle',
      'dialog',
      'notification',
      'hud',
      'prompt',
      'reticle',
      'popup',
      'death',
      'inventory',
      'crafting',
    ]);
  });

  test('subtitle', () {
    final m = model('subtitle', {
      'ui_subtitle_text': {
        'shown': true,
        'text': 'Well, hello.',
        'reveal': 0.1,
        'speed': 5.0,
        'textColor': 0xFF0A0B0C.toDouble(),
      },
    });
    expect(facts('subtitle', m), {
      'line': {'text': 'Well, ', 'whole': 'Well, hello.', 'color': '#0a0b0c'},
    });
    m.set('subtitle', 'ui_subtitle_text', 'shown', false);
    expect(facts('subtitle', m), isNull);
  });

  test('dialog with a controller', () {
    final m = model('dialog', {
      for (final i in [1, 3])
        'ui_dialog_controller$i': {
          'shown': true,
          'alpha': 0.5,
          'text': 'Choice $i',
          'textColor': 0xFFDFDFDF.toDouble(),
        },
    });
    expect(facts('dialog', m), {
      'choices#1': {
        'number': 1.0,
        'text': 'Choice 1',
        'selected': false,
        'fade': 0.5,
        'button': 'a',
      },
      'choices#3': {
        'number': 3.0,
        'text': 'Choice 3',
        'selected': false,
        'fade': 0.5,
        'button': 'x',
      },
    });
  });

  test('notification of both seasons', () {
    final two = model('notification', {
      'text': {
        'visible': true,
        'text': 'Petra will remember that.',
        'node': 'n1',
        'alpha': 0.25,
      },
      'relationship': {'node': 'n1'},
      'choice': {'node': 'n0'},
    });
    expect(facts('notification', two), {
      'note': {
        'kind': 'relationship',
        'text': 'Petra will remember that.',
        'fade': 0.25,
      },
    });
    // The icon's parent is visible all the time, one of its icons with it.
    final idle = model('notification', {
      'move': {'visible': true},
    });
    expect(facts('notification', idle), isNull);
    final move = model('notification', {
      'move': {'visible': true, 'keyboard': true},
    });
    expect(facts('notification', move), {
      'note': {'kind': 'move', 'text': '', 'fade': 1.0},
    });
    final one = model('ui_notification', {
      'ui_notification_background': {'shown': true, 'alpha': 0.75},
      'ui_notification_tutorialText': {'shown': true, 'text': 'Look around.'},
    });
    expect(facts('notification', one), {
      'note': {'kind': 'tutorial', 'text': 'Look around.', 'fade': 0.75},
    });
  });

  test('hud', () {
    final m = model('health', {
      'player': {'hearts': 7.5},
      'ui_health_heart1': {'shown': true},
    });
    expect(facts('hud', m), {
      'health': {'hearts': 7.5, 'most': 10.0},
    });
    m.set('health', 'ui_health_heart1', 'shown', false);
    expect(facts('hud', m), isNull);
  });

  testWidgets('the layer leaves out a screen that another stands in for', (
    tester,
  ) async {
    final m = model('subtitle', {
      'ui_subtitle_text': {'shown': true, 'text': 'Hello', 'sy': 0.1},
    });
    final ui = UiReplica()..apply(m.takeDelta()!);
    final standIns = UiStandIns();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: UiLayer(
          ui: ui,
          kit: ValueNotifier(UiKit.empty()),
          screenOf: (s) => Offset.zero & s,
          post: (_) {},
          standIns: standIns,
        ),
      ),
    );
    expect(find.byType(UiText), findsOneWidget);
    standIns.add(UiReplaceables.all['subtitle']!);
    await tester.pump();
    await tester.pump();
    expect(find.byType(UiText), findsNothing);
    standIns.remove(UiReplaceables.all['subtitle']!);
    await tester.pump();
    await tester.pump();
    expect(find.byType(UiText), findsOneWidget);
  });
}
