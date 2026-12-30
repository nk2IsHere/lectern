// A mod that is a program of its own. It adds a slider to Settings, Graphics
// and draws each finished frame once more with stronger or weaker colours.
import 'dart:typed_data';

import 'package:lectern_mod/lectern_mod.dart';

void main(List<String> arguments, Object? start) =>
    runMod(start, player: ColourStrength.new);

final class ColourStrength extends Player {
  /// The player's option that keeps the slider. Its name starts with the title
  /// of the mod, as all mods share the options.
  static const _option = 'Colour Strength - Amount';

  /// The strength, 0 for black and white, 1 for the game's own colours.
  double _amount = 1;

  /// The values of the block `Film` in the shader. They stay from frame to
  /// frame, so a frame makes no garbage.
  final _values = Float32List(4);
  late final _bytes = _values.buffer.asUint8List();

  @override
  void optionsChanged() =>
      _amount = double.tryParse(options[_option] ?? '') ?? 1;

  @override
  List<SettingRow> settings(String tab) => [
    if (tab == 'graphics')
      SliderRow(
        'colourStrength',
        'Colour Strength',
        description:
            'Makes the colours of the game stronger or weaker. At 0% the game '
            'is black and white.',
        value: _amount / 2,
        defaultValue: 0.5,
        step: 0.05,
        text: '${(_amount * 100).round()}%',
        onChanged: (value) =>
            options.set(_option, (value * 2).toStringAsFixed(2)),
      ),
  ];

  @override
  bool get drawsLast => true;

  /// Without a pass Lectern shows the frames as they are, which costs nothing.
  @override
  LastPass? get lastPass => _amount == 1
      ? null
      : const LastPass(program: 'colour_strength/film.frag', block: 'Film');

  @override
  Uint8List? drawFrame(Frame frame) {
    _values
      ..[0] = _amount
      ..[1] = frame.brightness
      ..[2] = frame.displayValues ? 1 : 0;
    return _bytes;
  }
}
