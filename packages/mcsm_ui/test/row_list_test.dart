import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/src/menu/row_list.dart';

void main() {
  Widget list(List<FocusNode> nodes) => Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: SizedBox(
        width: 200,
        height: 350,
        child: UiRowList(
          heights: [for (final _ in nodes) 100.0],
          rows: [
            for (final (i, n) in nodes.indexed)
              Focus(focusNode: n, child: Text('row $i')),
          ],
        ),
      ),
    ),
  );

  testWidgets('a long list shows whole rows and follows the focus', (
    tester,
  ) async {
    final nodes = [for (var i = 0; i < 5; i++) FocusNode()];
    addTearDown(() {
      for (final n in nodes) {
        n.dispose();
      }
    });
    await tester.pumpWidget(list(nodes));
    // Three whole rows fit in 350 pixels; the fourth is not cut.
    expect(tester.getSize(find.byType(ClipRect)).height, 300);
    final top = tester.getTopLeft(find.byType(ClipRect)).dy;
    expect(tester.getTopLeft(find.text('row 0')).dy, top);

    nodes[4].requestFocus();
    await tester.pumpAndSettle();
    // The last row shows at the bottom, rows 2 to 4 whole.
    expect(tester.getTopLeft(find.text('row 2')).dy, top);
  });

  testWidgets('rows that fit show as one column', (tester) async {
    final nodes = [for (var i = 0; i < 3; i++) FocusNode()];
    addTearDown(() {
      for (final n in nodes) {
        n.dispose();
      }
    });
    await tester.pumpWidget(list(nodes));
    expect(find.byType(ClipRect), findsNothing);
    expect(find.text('row 2'), findsOneWidget);
  });
}
