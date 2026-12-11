// An agent's key reads with key marks: a check reads again only the keys
// marked after the reads last held, and answers as a full check does.
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show KeyMarks, symbolKey;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look/src/render/builder/agent_reads.dart';
import 'package:test/test.dart';

void main() {
  final values = <String, Object?>{'A': 1, 'B': 2.5, 'C': 'x'};
  final asked = <String>[];
  final marks = KeyMarks();
  SceneAgent agent({KeyMarks? withMarks}) => SceneAgent(
    name: 'agent',
    keys: (k) {
      asked.add(k);
      return values[k];
    },
    position: const [],
    rotation: const [],
    world: Float32List(16),
    keyMarks: withMarks,
  );

  void write(String key, Object? v) {
    values[key] = v;
    marks.mark(symbolKey(key));
  }

  test('a check reads again only the marked keys', () {
    final a = agent(withMarks: marks);
    final reads = KeyReads(a);
    for (final k in ['A', 'B', 'C']) {
      reads.put(k, snapRead(a.keys(k)));
    }
    asked.clear();
    expect(reads.holds(a), isTrue);
    expect(asked, isEmpty);
    write('B', 2.5);
    expect(reads.holds(a), isTrue);
    expect(asked, ['B']);
    asked.clear();
    expect(reads.holds(a), isTrue);
    expect(asked, isEmpty);
    write('C', 'y');
    expect(reads.holds(a), isFalse);
    final changed = <String>[];
    reads.changedOn(a, changed);
    expect(changed, ['C']);
    reads
      ..put('C', snapRead(values['C']))
      ..held(a);
    asked.clear();
    expect(reads.holds(a), isTrue);
    expect(asked, isEmpty);
    marks.markAll();
    expect(reads.holds(a), isTrue);
    expect(asked, ['A', 'B', 'C']);
  });

  test('without marks every key is read again', () {
    final a = agent();
    final reads = KeyReads(a)..put('A', snapRead(values['A']));
    asked.clear();
    expect(reads.holds(a), isTrue);
    expect(asked, ['A']);
    values['A'] = 3;
    expect(reads.holds(a), isFalse);
  });
}
