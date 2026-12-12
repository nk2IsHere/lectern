// The Button Prompts row of the Controls tab, with the style that Auto takes
// for the pad in use and the connected pads in its panel.
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_pad/prismarine_pad.dart' show PadDevice;

import '../platform/active_input.dart' show padVendor;
import 'game_menu.dart' show PlayerOptions;

const _styleLabels = {
  UiPadStyle.xbox: 'Xbox',
  UiPadStyle.playStation: 'PlayStation',
  UiPadStyle.nintendo: 'Nintendo',
};

const _makers = {0x054c: 'Sony', 0x057e: 'Nintendo'};

/// Makers of pads that take Xbox glyphs, which the panel gives.
const _otherMakers = {
  0x045e: 'Microsoft',
  0x046d: 'Logitech',
  0x0e6f: 'PDP',
  0x0f0d: 'Hori',
  0x24c6: 'PowerA',
  0x2dc8: '8BitDo',
  0x28de: 'Valve',
};

/// The pad in use among [pads], the one of the name [inUse] or else the
/// first. Null without pads.
PadDevice? padInUse(List<PadDevice> pads, String inUse) =>
    pads.where((d) => d.name == inUse).firstOrNull ?? pads.firstOrNull;

/// The row's value for Auto, with the style it takes for the pad in use.
String autoPromptsLabel(List<PadDevice> pads, String inUse) {
  final d = padInUse(pads, inUse);
  if (d == null) return 'Auto';
  return 'Auto (${_styleLabels[uiPadStyleOf(d.name, padVendor(d.uuid))]})';
}

/// The panel's lines on the connected pads: the pad in use, the style that
/// Auto takes for it and its ground, then the other pads.
String padsText(List<PadDevice> pads, String inUse) {
  final d = padInUse(pads, inUse);
  if (d == null) return 'No controller is connected.';
  final vendor = padVendor(d.uuid);
  final (:style, :by) = uiPadStyleFor(d.name, vendor);
  final symbols = 'Auto shows ${_styleLabels[style]} symbols';
  final ground = switch (by) {
    UiPadStyleBy.vendor => '$symbols for this ${_makers[vendor]} controller.',
    UiPadStyleBy.name => '$symbols for it, based on its name.',
    UiPadStyleBy.other when vendor == 0 =>
      '$symbols for it, as its maker is not known.',
    UiPadStyleBy.other when _otherMakers[vendor] != null =>
      '$symbols for this ${_otherMakers[vendor]} controller.',
    UiPadStyleBy.other =>
      '$symbols for it, as it is not made by Sony or Nintendo.',
  };
  final others = [
    for (final o in pads)
      if (!identical(o, d)) _label(o),
  ];
  return [
    'In use: ${_label(d)}. $ground',
    if (others.isNotEmpty) 'Also connected: ${_list(others)}.',
  ].join('\n');
}

String _label(PadDevice d) => d.name.isEmpty ? 'Unnamed controller' : d.name;

String _list(List<String> names) => names.length == 1
    ? names.single
    : '${names.take(names.length - 1).join(', ')} and ${names.last}';

/// The Button Prompts row for the player's options [o].
UiSettingChoice promptsRow(PlayerOptions o) => UiSettingChoice(
  'prompts',
  'Button Prompts',
  values: [
    autoPromptsLabel(o.pads, o.padInUse),
    'Xbox',
    'PlayStation',
    'Nintendo',
  ],
  index: switch (o.prompts) {
    null => 0,
    UiPadStyle.xbox => 1,
    UiPadStyle.playStation => 2,
    UiPadStyle.nintendo => 3,
  },
  defaultIndex: 0,
  onChanged: (i) => o.onPrompts?.call(i == 0 ? null : UiPadStyle.values[i - 1]),
  description:
      'The button symbols that the game shows for a controller. Auto '
      'matches the controller in use. It shows PlayStation symbols for Sony '
      'controllers, Nintendo symbols for Nintendo controllers and Xbox '
      'symbols for all others.\n\n'
      '${padsText(o.pads, o.padInUse)}',
);
