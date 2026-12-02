// The Button Prompts row shows the style that Auto takes for the pad in use
// and names the connected pads in its panel.
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/menu/prompts_row.dart';
import 'package:mcsm_player/src/app/platform/active_input.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_pad/prismarine_pad.dart';

// A DualSense over Bluetooth, an Xbox pad over USB, a Switch Pro pad, a
// third-party pad that SDL names after the PS4's and a pad whose GUID
// holds no vendor.
const _dualSense = PadDevice(
  uuid: '050000004c050000e60c000000010000',
  name: 'DualSense Wireless Controller',
);
const _xbox = PadDevice(
  uuid: '030000005e040000130b000011050000',
  name: 'Xbox Wireless Controller',
);
const _pro = PadDevice(
  uuid: '030000007e0500000920000011810000',
  name: 'Pro Controller',
);
const _hori = PadDevice(
  uuid: '030000000d0f0000ee00000011010000',
  name: 'PS4 Controller',
);
const _plain = PadDevice(
  uuid: '05000000736f6d65206e616d65000000',
  name: 'Some Pad',
);

void main() {
  test('Auto shows the style of the pad in use, alone without a pad', () {
    expect(autoPromptsLabel(const [], ''), 'Auto');
    expect(autoPromptsLabel(const [_dualSense], ''), 'Auto (PlayStation)');
    expect(autoPromptsLabel(const [_xbox, _pro], ''), 'Auto (Xbox)');
    expect(
      autoPromptsLabel(const [_xbox, _pro], 'Pro Controller'),
      'Auto (Nintendo)',
    );
    // A pad in use that went away gives way to the first one left.
    expect(autoPromptsLabel(const [_xbox], 'Pro Controller'), 'Auto (Xbox)');
  });

  test('the panel names the pad in use, its ground and the other pads', () {
    expect(padsText(const [], ''), 'No controller is connected.');
    expect(
      padsText(const [_dualSense], ''),
      'In use: DualSense Wireless Controller. Auto shows PlayStation glyphs '
      'for it, by the USB vendor id of Sony (054C).',
    );
    expect(
      padsText(const [_hori], ''),
      'In use: PS4 Controller. Auto shows PlayStation glyphs for it, by its '
      'name.',
    );
    expect(
      padsText(const [_plain], ''),
      'In use: Some Pad. Auto shows Xbox glyphs for it. Its name is not '
      'Sony\'s or Nintendo\'s and SDL gives no USB vendor id for it.',
    );
    expect(
      padsText(const [_xbox, _dualSense, _pro], 'Pro Controller'),
      'In use: Pro Controller. Auto shows Nintendo glyphs for it, by the USB '
      'vendor id of Nintendo (057E).\n'
      'Also connected: Xbox Wireless Controller and DualSense Wireless '
      'Controller.',
    );
    expect(
      padsText(const [_xbox], ''),
      'In use: Xbox Wireless Controller. Auto shows Xbox glyphs for it. '
      'Neither its USB vendor id (045E) nor its name is Sony\'s or '
      'Nintendo\'s.',
    );
  });

  test('a fake pad plugged in becomes the pad in use and its style', () {
    final watch = ActiveInputWatch.shared;
    addTearDown(() {
      watch.fakePads.clear();
      UiActiveInput.padType = UiPadStyle.xbox;
    });
    watch.plug(_xbox);
    watch.plug(_dualSense);
    expect(watch.padName, 'DualSense Wireless Controller');
    expect(UiActiveInput.padType, UiPadStyle.playStation);
    watch.unplug('DualSense Wireless Controller');
    expect(watch.fakePads, [_xbox]);
    expect(watch.padName, 'Xbox Wireless Controller');
    expect(UiActiveInput.padType, UiPadStyle.xbox);
  });
}
