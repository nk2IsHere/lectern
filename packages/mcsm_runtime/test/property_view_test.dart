import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

void main() {
  // Review Focus 1: 16 lowercase hex digits are a key already (unresolved
  // chore keys); anything else is a name to hash.
  test('keyOf: names hash; 16 lowercase hex digits are taken as the key', () {
    expect(
      keyOf('Runtime: Visible'),
      PropertyStore.parseKey(symbolOf('Runtime: Visible')),
    );
    expect(
      keyOf('07c2a8e2cc116f34'),
      PropertyStore.parseKey('07c2a8e2cc116f34'),
    );
    expect(
      keyOf('07C2A8E2CC116F34'),
      PropertyStore.parseKey(symbolOf('07C2A8E2CC116F34')),
    );
    expect(
      keyOf('07c2a8e2cc116f3'),
      PropertyStore.parseKey(symbolOf('07c2a8e2cc116f3')),
    );
    expect(keyOf('Runtime: Visible'), keyOf('Runtime: Visible'));
  });
}
