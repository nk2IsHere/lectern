import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:test/test.dart';

void main() {
  test(
    'symbolOf is Telltale\'s Symbol (CRC-64/ECMA of the lowercased name)',
    () {
      expect(symbolOf('_*_**_TheEnd_**_*_'), nullDlgObjId);
      expect(symbolOf('Choice Display Text'), 0xbf8120cd40f4b410);
      expect(symbolOf('CS_TREEHOUSE'), symbolOf('cs_treeHouse'));
      expect(symbolOf(''), 0);
    },
  );
}
