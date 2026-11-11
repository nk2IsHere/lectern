import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  test('a line names its inline images with or without .d3dtx', () {
    MetaObject line(String text) => MetaObject(
      'LanguageRes',
      fields: {
        'mResolvedLocalData': MetaObject(
          'LanguageResLocal',
          fields: {'mText': text},
        ),
      },
    );
    final lang = MetaObject(
      'LanguageDB',
      fields: {
        'mLanguageResources': MetaMap([
          (
            1,
            line(
              'Hold down ^imageScale:0.9^'
              '<ui_notification_keyboardAndMouseShift:-20> to walk faster.',
            ),
          ),
          (
            2,
            line(
              'To move use <ui_notification_keyboardAndMouseWasd.d3dtx:-20>.',
            ),
          ),
          (3, line('No images here.')),
        ]),
      },
    );
    expect(landbTextImages(lang), {
      'ui_notification_keyboardAndMouseShift.d3dtx',
      'ui_notification_keyboardAndMouseWasd.d3dtx',
    });
  });
}
