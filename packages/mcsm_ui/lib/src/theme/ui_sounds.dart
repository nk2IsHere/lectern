/// The sounds of S2's menus, FMOD events of its Common bank, which
/// UI_ListButton.lua and UI_Legend.lua give as `/Common/Menu/Main/…`.
/// [SRC UI_ListButton.lua "Button - Sound Press", UI_Legend.lua]
enum UiSound {
  /// A button pressed.
  press('ui_press'),

  /// The selection moved to another item.
  select('ui_select'),

  /// A locked button pressed.
  locked('ui_locked'),

  /// Back to the previous menu.
  back('ui_back'),

  /// A slider moved up or down.
  sliderUp('ui_sliderIncrease'),
  sliderDown('ui_sliderDecrease'),

  /// A popup opened or closed.
  popupShow('ui_popup_show'),
  popupHide('ui_popup_hide');

  const UiSound(this.file);

  /// The event's last path part in the bank.
  final String file;

  /// The event's path in S2's Common bank.
  String get event =>
      'event:/Common/100+201 Common/Com SFX/Mojang source SFX/menu UI/$file';
}

/// Plays the UI's sounds. The player gives one that plays the season's
/// events. [silent] plays nothing.
abstract class UiSounds {
  const UiSounds();

  void play(UiSound sound);

  static const UiSounds silent = _Silent();
}

class _Silent extends UiSounds {
  const _Silent();

  @override
  void play(UiSound sound) {}
}

/// The pace of a slider's sounds. A drag changes the value many times a
/// second, and each change would start its sound again.
abstract final class UiSliderPace {
  static final _clock = Stopwatch()..start();
  static int _last = -1000;

  /// The shortest time between two slider sounds.
  static const gapMs = 110;

  /// True when a slider's sound may play now. Notes the play.
  static bool due() {
    final now = _clock.elapsedMilliseconds;
    if (now - _last < gapMs) return false;
    _last = now;
    return true;
  }
}
