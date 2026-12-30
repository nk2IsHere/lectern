// A mod that prints in a loop does not fill the output of Lectern.
import 'dart:async';

import 'package:lectern_mod/host.dart';
import 'package:test/test.dart';

final class _Loud extends Player {
  @override
  List<SettingRow> settings(String tab) {
    for (var i = 0; i < 5000; i++) {
      // ignore: avoid_print
      print('line $i');
    }
    return const [];
  }
}

final class _Lectern implements PlayerOrders {
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

void main() {
  test('of the lines of one second the first twenty come through', () {
    final lines = <String>[];
    runZoned(
      () => PlayerHost.direct(
        _Loud.new,
        _Lectern(),
        folders: const ModFolders(own: '', data: '', cache: ''),
      ).settings('graphics'),
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => lines.add(line),
      ),
    );
    expect(lines.first, 'line 0');
    expect(lines.where((l) => l.startsWith('line')).length, lessThan(50));
    expect(lines, contains('too many texts, the rest is counted.'));
  });
}
