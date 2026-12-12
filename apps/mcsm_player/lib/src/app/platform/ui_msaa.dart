// The MSAA sample count of the root layer, the layer that Flutter draws the
// player's widgets into: the menus, the screens in play and the game's
// picture under them. The engine draws it at 4x unless the player sets
// another count (flutter_gpu G24, engine patch 0049).
import 'package:flutter/scheduler.dart';
import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:mcsm_ui/mcsm_ui.dart';

/// The option in the player's render options, a sample count of
/// [uiMsaaCounts]. Without it the count is [uiMsaaDefault].
const uiMsaaKey = 'Player - Interface MSAA';

/// The counts that the option takes, in the order of its values.
const uiMsaaCounts = [1, 2, 4, 8];

/// The count without the option.
const uiMsaaDefault = 4;

/// The count of [prefs].
int uiMsaaOf(Map<String, String> prefs) =>
    switch (int.tryParse(prefs[uiMsaaKey] ?? '')) {
      final n? when uiMsaaCounts.contains(n) => n,
      _ => uiMsaaDefault,
    };

/// The label of the count [n].
String uiMsaaLabel(int n) => n == 1 ? 'Off' : '${n}x';

/// The player's interface anti-aliasing over the player's options [o].
/// [deviceCounts] is the mask of the counts that the GPU has.
UiSettingChoice uiMsaaRow(UiOptions o, {int? deviceCounts}) {
  final counts = deviceCounts ?? gpu.prismarineRootSampleCounts;
  final n = uiMsaaOf(o.prefs);
  return UiSettingChoice(
    'uiMsaa',
    'Interface Anti-Aliasing',
    values: [for (final c in uiMsaaCounts) uiMsaaLabel(c)],
    index: uiMsaaCounts.indexOf(n),
    defaultIndex: uiMsaaCounts.indexOf(uiMsaaDefault),
    onChanged: (i) {
      final c = uiMsaaCounts[i];
      o.setPref(uiMsaaKey, c == uiMsaaDefault ? null : '$c');
    },
    valueDisabled: (i) => counts & uiMsaaCounts[i] == 0
        ? 'This graphics card has no ${uiMsaaLabel(uiMsaaCounts[i])}.'
        : null,
    description:
        'Smooths the edges of the shapes of the menus and of the screens '
        'in play. Higher values take more graphics memory on some cards. '
        'At 4K on an NVIDIA card it takes 30 MB at Off, 130 MB at 2x, '
        '255 MB at 4x and 510 MB at 8x. The default is 4x.',
  );
}

/// Gives the engine the count of the player's render options at the start
/// and after each change.
final class UiMsaaSetting extends UiSettingsExtension {
  UiMsaaSetting({this.log});

  /// Receives a line when the count in effect changes.
  final void Function(String line)? log;

  int _asked = uiMsaaDefault;

  @override
  void optionsChanged(Map<String, String> prefs) {
    final n = uiMsaaOf(prefs);
    if (n == _asked) return;
    _asked = n;
    final got = gpu.prismarineRootSampleCount(n);
    // The next frame makes the layer again at the new count. A screen that
    // does not change asks for no frame of its own.
    SchedulerBinding.instance.scheduleForcedFrame();
    log?.call(
      got == n
          ? 'interface anti-aliasing: ${uiMsaaLabel(n)}'
          : 'interface anti-aliasing: ${uiMsaaLabel(n)} asked, '
                '${uiMsaaLabel(got)} in use (the graphics card has no '
                '${uiMsaaLabel(n)})',
    );
  }
}
