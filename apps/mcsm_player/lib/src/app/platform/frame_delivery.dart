// The player's frame delivery: the picture that each display frame paints,
// every finished one in turn or the newest (prismarine's
// FrameRunner.takePicture).
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_render/prismarine_render.dart' show PictureChoice;

/// The option in the player's render options: `low latency` for the newest
/// picture. Without it every finished picture shows in turn (Smooth).
const frameDeliveryKey = 'Player - Frame Delivery';

/// The picture choice of [prefs].
PictureChoice frameDeliveryOf(Map<String, String> prefs) =>
    prefs[frameDeliveryKey] == 'low latency'
    ? PictureChoice.newest
    : PictureChoice.inTurn;

/// The player's frame delivery over the player's options [o].
UiSettingChoice frameDeliveryRow(UiOptions o) => UiSettingChoice(
  'frameDelivery',
  'Frame Delivery',
  values: const ['Smooth', 'Low Latency'],
  index: frameDeliveryOf(o.prefs) == PictureChoice.newest ? 1 : 0,
  defaultIndex: 0,
  onChanged: (i) => o.setPref(frameDeliveryKey, i == 1 ? 'low latency' : null),
  description:
      'Smooth shows every finished frame in turn and Low Latency only the '
      'newest one. The default is Smooth. At 120 Hz Smooth shows a frame two '
      'display frames after the game\'s step where Low Latency takes one or '
      'two, but Low Latency dropped 6 to 16 % of the frames in tests.',
);

/// Keeps the frame delivery of the player's render options for the session
/// in play, which reads it every frame.
final class FrameDeliverySetting extends UiSettingsExtension {
  /// The picture choice in effect, as [frameDeliveryOf] gives it.
  static PictureChoice pictures = PictureChoice.inTurn;

  @override
  void optionsChanged(Map<String, String> prefs) =>
      pictures = frameDeliveryOf(prefs);
}
