// A mistake that throws for every render object at its place, such as a
// `Positioned` outside of a `Stack` in a release build. Flutter puts an error
// widget there, which must not throw again.
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_mod_screens/mcsm_mod_screens.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_ui/prismarine_ui.dart';
import 'package:rfw/rfw.dart';

import 'mod_screen_samples.dart';

/// Throws as it gets a child. A debug build finds the mistake of the sample
/// earlier and would not throw.
class _Misplaced extends ParentDataWidget<FlexParentData> {
  const _Misplaced() : super(child: const SizedBox());

  @override
  void applyParentData(RenderObject renderObject) =>
      throw StateError('no place');

  @override
  Type get debugTypicalAncestorWidgetClass => Flex;
}

void main() {
  setUp(ModScreenErrors.install);

  testWidgets('a screen with a misplaced widget stops alone', (t) async {
    final mods = await loadMod(t, 'm', {
      'screens/main.rfwtxt': '''
import core;
import lectern;
widget root = switch data.a.wrong {
  true: Center(child: Button(label: "b")),
  default: Text(text: "fine"),
};
''',
    });
    mods.screens['m.main']!.runtime.update(
      const LibraryName([lecternLibrary]),
      LocalWidgetLibrary({
        'Text': (_, _) => const Text('fine'),
        'Button': (_, _) => const Column(children: [_Misplaced()]),
      }),
    );
    final model = UiModel()
      ..open('m.main')
      ..set('m.main', 'a', 'wrong', false);
    final ui = UiReplica()..apply(model.takeDelta()!);
    var stopped = 0;
    mods.onStopped = () => stopped++;
    await t.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          children: [
            const Text('beside'),
            ModScreenLayer(
              screens: mods,
              ui: ui,
              kit: ValueNotifier(UiKit.empty()),
              screenOf: (s) => Offset.zero & s,
              post: (_) {},
            ),
          ],
        ),
      ),
    );
    await t.pump();
    expect(find.text('fine'), findsOneWidget);
    model.set('m.main', 'a', 'wrong', true);
    ui.apply(model.takeDelta()!);
    final errors = <FlutterErrorDetails>[];
    final before = FlutterError.onError;
    FlutterError.onError = errors.add;
    await t.pump();
    expect(errors, isNotEmpty);
    expect(errors.length, lessThan(4));
    errors.clear();
    for (var i = 0; i < 4; i++) {
      await t.pump();
    }
    FlutterError.onError = before;
    expect(errors, isEmpty);
    expect(stopped, 1);
    expect(mods.problems['m.main'], contains('no place'));
    expect(find.text('beside'), findsOneWidget);
    expect(find.text('fine'), findsNothing);
  });
}
