// The save slot of a run after a jump back by a cut (a replay that the run
// goes on from) and after a jump to a scene (a branch in another slot).
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

const _slot = 'saveslot2.bundle';
const _log = '_saveslot2_id.estore';
final _node = symbolOfLua('Executing Dialog Node');

/// The dialog nodes in [store], in their order.
List<int> _nodes(EventStore store) => [
  for (final e in store.events) e.valuesOf(_node)!.single.value as int,
];

EventStore _read(String dir, String name) => EventStore.fromJson(
  jsonDecode(File('$dir/estores/$name.json').readAsStringSync()) as Map,
);

List<String> _names(String dir, String sub) => [
  if (Directory('$dir/$sub').existsSync())
    for (final f in Directory('$dir/$sub').listSync()) f.uri.pathSegments.last,
]..sort();

Map _index(String dir) =>
    jsonDecode(File('$dir/store.json').readAsStringSync()) as Map;

/// A folder of the test with bundles [names] and an index of them.
String _store(String name, List<String> names) {
  final dir = Directory.systemTemp.createTempSync('mcsm_$name');
  addTearDown(() => dir.deleteSync(recursive: true));
  for (final n in names) {
    File('${dir.path}/bundles/$n.json')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode({'name': n, 'entries': {}}));
  }
  File('${dir.path}/store.json').writeAsStringSync(
    jsonEncode({
      'created': <String>[],
      'locations': {for (final n in names) n: '<user>'},
      'children': <String, Object?>{},
    }),
  );
  return dir.path;
}

GameSession _session(UserStore store) {
  final f = SessionFixture(store: store);
  addTearDown(f.close);
  final s = f.session;
  s.prefs.setLocal(symbolOfLua('Saved Game Bundle'), 'String', _slot);
  final values = s.runtime.props.detached('bundle:$_slot/metadata_slot.prop')
    ..setLocal(symbolOfLua('Latest Serial'), 'int32', 4)
    ..setLocal(symbolOfLua('Latest Save'), 'String', '_saveslot2_a.bundle');
  s.resources.bundles[_slot] = {'metadata_slot.prop': values};
  s.resources.resourceLocations[_slot] = '<user>';
  return s;
}

/// The game's log runs dialog node [id].
void _say(GameSession s, int id) {
  final log = s.events.ensureStore(_log);
  log.events.add(
    LoggedEvent(++log.lastEventId, [
      (_node, [LoggedValue.integer(id)]),
    ]),
  );
}

void main() {
  test('a run that goes on after its replay saves in its own slot of the live '
      'store, without the saves that it made later', () {
    final live = _store('live', [
      'saveslot1.bundle',
      _slot,
      '_saveslot2_a.bundle',
      '_saveslot2_b.bundle',
      '_saveslot21_a.bundle',
    ]);
    File('$live/previews/_saveslot2_b.bundle.png')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync([0]);
    final s = _session(
      UserStore(_store('kept', [_slot]), writable: false, live: live),
    );
    // The replay makes the first save again and stops before the second.
    s.resources.bundles['_saveslot2_a.bundle'] = {};
    s.resources.resourceLocations['_saveslot2_a.bundle'] = '<user>';
    _say(s, 1);
    expect(s.store!.save(s, _slot), isFalse);
    expect(_names(live, 'estores'), isEmpty);

    s.store!.goOn(s);
    expect(_names(live, 'bundles'), [
      '_saveslot21_a.bundle.json',
      '_saveslot2_a.bundle.json',
      'saveslot1.bundle.json',
      '$_slot.json',
    ]);
    expect(_names(live, 'previews'), isEmpty);
    expect(_nodes(_read(live, _log)), [1]);
    expect((_index(live)['locations'] as Map).keys.toSet(), {
      'saveslot1.bundle',
      '_saveslot21_a.bundle',
      _slot,
      '_saveslot2_a.bundle',
    });

    _say(s, 2);
    expect(s.store!.save(s, _log), isTrue);
    expect(_nodes(_read(live, _log)), [1, 2]);
    expect(_index(live)['locations'], contains('_saveslot21_a.bundle'));
  });

  test('a replay without a live store saves nothing after it', () {
    final kept = _store('kept', [_slot]);
    final s = _session(UserStore(kept, writable: false));
    _say(s, 1);
    s.store!.goOn(s);
    expect(s.store!.save(s, _log), isFalse);
    expect(_names(kept, 'estores'), isEmpty);
  });

  test('a run that went back before its first save leaves its slot empty', () {
    final live = _store('live', [_slot, '_saveslot2_a.bundle']);
    final s = _session(
      UserStore(_store('kept', []), writable: false, live: live),
    );
    _say(s, 1);
    s.store!.goOn(s);
    expect(_names(live, 'bundles'), isEmpty);
    expect(_names(live, 'estores'), isEmpty);
  });

  test('a branch at a scene takes the choices from before that scene, and no '
      'save', () {
    final live = _store('live', [
      _slot,
      '_saveslot2_a.bundle',
      'saveslot0.bundle',
      '_saveslot0_old.bundle',
    ]);
    final s = _session(UserStore(live));
    s.markScript('First.lua', loaded: false);
    _say(s, 1);
    s.markScript('Second', loaded: false);
    _say(s, 2);
    // A save of the scene loads it again.
    s.markScript('Second.lua', loaded: true);
    _say(s, 3);
    final before = File('$live/bundles/$_slot.json').readAsStringSync();
    List<int> branch(String script) {
      UserStore(live).branch(s, 'saveslot0.bundle', script);
      return _nodes(_read(live, '_saveslot0_id.estore'));
    }

    expect(branch('Third'), [1, 2, 3], reason: 'a scene still to come');
    expect(branch('second'), [1]);
    expect(branch('First'), isEmpty);
    expect(_names(live, 'bundles'), [
      '_saveslot2_a.bundle.json',
      'saveslot0.bundle.json',
      '$_slot.json',
    ]);
    expect(File('$live/bundles/$_slot.json').readAsStringSync(), before);
    expect(_names(live, 'estores'), ['_saveslot0_id.estore.json']);

    // The slot's values without the save that it does not hold.
    final next = _session(UserStore(live));
    final values =
        next.resources.bundles['saveslot0.bundle']!['metadata_slot.prop']!;
    expect(values.get(symbolOfLua('Latest Serial'))?.value, 4);
    expect(values.ownKeys, isNot(contains(symbolOfLua('Latest Save'))));
    expect(
      _index(live)['locations'],
      containsPair('_saveslot0_id.estore', '<user>'),
    );
    expect(_index(live)['created'], contains('_saveslot0_id.estore'));
  });

  test('a mark whose event the game deleted cuts nothing', () {
    final log = EventStore('a.estore')
      ..events.addAll([LoggedEvent(1, const []), LoggedEvent(7, const [])])
      ..scripts.addAll({'x/first': 1, 'x/gone': 5});
    expect(log.markOf('x/gone'), isNull);
    log.cutAt('x/gone');
    expect(log.events, hasLength(2));
    log.cutAt('x/first');
    expect([for (final e in log.events) e.id], [1]);
    expect(EventStore.fromJson(log.toJson()).scripts, log.scripts);
  });

  test('the marks of a snapshot give each store its own again', () {
    EventLogger logger() => EventLogger()
      ..ensureStore('_saveslot1_id.estore')
      ..ensureStore(_log)
      ..removeStore('gone.estore');
    final from = logger(), to = logger();
    expect(from.marks, isEmpty);
    from.held(_log)!.scripts.addAll({'x/first': 0, 'x/second': 9});
    from.begun.add('x/third');
    to.marks = from.marks;
    expect(to.held(_log)!.scripts, {'x/first': 0, 'x/second': 9});
    expect(to.held('_saveslot1_id.estore')!.scripts, isEmpty);
    expect(to.begun, {'x/third'});
    expect(to.marks, from.marks);
  });
}
