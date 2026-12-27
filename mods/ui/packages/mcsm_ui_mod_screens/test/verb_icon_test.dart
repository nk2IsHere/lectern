import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui_mod_screens/src/play/reticle_verbs.dart';

void main() {
  test('a verb has the icon of its preset, else that of its text', () {
    expect(verbIcon('Look At'), 'ui_icon_eye');
    expect(verbIcon('Look at'), 'ui_icon_eye');
    expect(verbIcon('Examine Cauldron'), 'ui_icon_eye');
    expect(verbIcon('Talk to'), 'ui_icon_talk');
    expect(verbIcon('Use'), 'ui_icon_hand');
    expect(verbIcon('Take Cake'), 'ui_icon_hand');
    expect(verbIcon(null), 'ui_icon_hand');
  });
}
