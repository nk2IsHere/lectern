import 'dart:io';

import 'package:test/test.dart';

import 'support/corpus.dart';
import 'support/mini_base.dart';

/// Every corpus program prints what the reference oracle printed.
void main() {
  for (final name in corpusPrograms()) {
    test(name, () {
      final want = File('test/corpus/golden/$name.out').readAsStringSync();
      expect(runCorpus(name, installMiniBase), want);
    });
  }
}
