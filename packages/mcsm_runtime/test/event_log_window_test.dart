import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

// A real-time run's event log keeps a window of its newest lines: readers go
// by position, the dropped lines count in base (and the non-real-time ones
// in baseKept), and the choices offered and made stay for the whole run.
void main() {
  test('trim keeps the window, positions hold, choices stay', () {
    final log = EventLog()..window = 8;
    log.add(0, 'line_start', {'text': 'Which way?'});
    log.add(0, 'choices', {'instance': 1});
    log.add(0, 'warning', {'what': 'x'});
    log.add(0, 'choice', {'instance': 1, 'index': 0});
    for (var i = 0; i < 8; i++) {
      log.add(i + 1.0, 'chore_start', {'file': '$i.chore'});
    }
    expect(log.end, 12);
    log.trim(2);
    expect(log.lines, hasLength(10), reason: 'not past what was read');
    expect((log.base, log.baseKept), (2, 2));
    log.add(9, 'chore_start', {'file': 'last.chore'});
    log.trim(2);
    expect(log.base, 2, reason: 'nothing more was read');
    log.trim(log.end);
    expect(log.lines, hasLength(8));
    expect(log.base, 5);
    expect(log.baseKept, 4, reason: 'the warning is real-time only');
    expect(log.end, 13);
    expect(log.since(11).map((l) => l['file']), ['7.chore', 'last.chore']);
    expect(log.since(0), same(log.lines));
    expect(log.since(13), isEmpty);
    expect(log.older.map((l) => l['type']), [
      'line_start',
      'choices',
      'choice',
    ]);
  });

  test('a log without a window keeps every line', () {
    final log = EventLog();
    for (var i = 0; i < 100; i++) {
      log.add(i.toDouble(), 'x');
    }
    log.trim(log.end);
    expect(log.lines, hasLength(100));
    expect(log.base, 0);
  });
}
