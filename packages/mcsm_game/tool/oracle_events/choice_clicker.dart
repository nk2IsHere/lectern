// Takes a run's choices as the S2 harness's branch script takes them in the
// exe (research/2026-11-03/s2c4/treasure-branch.txt), so both logs follow
// the same branch on the same frames.
import 'package:mcsm_game/mcsm_game.dart';

/// Clicks choice n's button `ui_dialog_mouse<picks[n]>` (1-based; 0 lets
/// the choice's timer run out).
///
/// A choice counts from the first frame one of its buttons shows, in a shown
/// scene, while the dialog's input map is active (DialogChoices.lua's
/// EnableInput activates Dialog.imap some frames after the buttons show), as
/// the harness's `#H.choices() > 0 and H.imap_active('Dialog')`. The harness
/// runs that test after each frame and clicks after the next one, so the
/// click is read two frames after the condition.
class ChoiceClicker {
  ChoiceClicker(this.g, this.picks);
  final GameSession g;
  final List<int> picks;

  /// Choices seen so far.
  int shown = 0;

  /// The time of each click.
  final clicks = <double>[];

  int _ready = 0;

  /// Called before each frame.
  void beforeTick() {
    if (!_on()) {
      _ready = 0;
      return;
    }
    if (++_ready == 1) shown++;
    if (_ready != 2 || shown > picks.length) return;
    final pick = picks[shown - 1];
    if (pick <= 0) return;
    final button = g.scenes.findAgent('ui_dialog_mouse$pick');
    if (button == null) return;
    for (final type in const [0, 1]) {
      for (final code in const [0x330, 0x300]) {
        g.post(InputEvent(code, type, controller: 4, agent: button));
      }
    }
    clicks.add(g.runtime.time);
  }

  bool _on() {
    if (!g.input.isActive('dialog.imap')) return false;
    for (var i = 1; i <= 8; i++) {
      final b = g.scenes.findAgent('ui_dialog_mouse$i');
      if (b != null && !b.hidden && !b.scene.hidden) return true;
    }
    return false;
  }
}
