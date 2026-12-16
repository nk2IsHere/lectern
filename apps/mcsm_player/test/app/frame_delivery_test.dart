import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/platform/frame_delivery.dart';
import 'package:mcsm_ui/mcsm_ui.dart' show UiOptions;
import 'package:prismarine_render/prismarine_render.dart' show PictureChoice;

/// The player's options over [prefs].
final class _Options implements UiOptions {
  _Options(this._prefs);

  final Map<String, String> _prefs;

  @override
  Map<String, String> get prefs => {..._prefs};

  @override
  void setPref(String key, String? value) =>
      value == null ? _prefs.remove(key) : _prefs[key] = value;

  @override
  void open(String page) {}

  @override
  void back() {}
}

void main() {
  test('Smooth without the option or with a value it does not take', () {
    expect(frameDeliveryOf(const {}), PictureChoice.inTurn);
    expect(
      frameDeliveryOf(const {frameDeliveryKey: 'x'}),
      PictureChoice.inTurn,
    );
    expect(
      frameDeliveryOf(const {frameDeliveryKey: 'low latency'}),
      PictureChoice.newest,
    );
  });

  test('the row stores Low Latency and gives Smooth back as the default', () {
    final prefs = <String, String>{};
    var row = frameDeliveryRow(_Options(prefs));
    expect(row.index, 0);
    expect(row.defaultIndex, 0);
    row.onChanged(1);
    expect(prefs[frameDeliveryKey], 'low latency');
    row = frameDeliveryRow(_Options(prefs));
    expect(row.index, 1);
    row.onChanged(0);
    expect(prefs.containsKey(frameDeliveryKey), isFalse);
  });

  test('the setting follows the options', () {
    final s = FrameDeliverySetting()
      ..optionsChanged(const {frameDeliveryKey: 'low latency'});
    expect(FrameDeliverySetting.pictures, PictureChoice.newest);
    s.optionsChanged(const {});
    expect(FrameDeliverySetting.pictures, PictureChoice.inTurn);
  });
}
