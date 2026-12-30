/// One frame for the last pass. Lectern fills the same object for each frame.
final class Frame {
  /// The number of the renderer that draws the frame. Lectern can have more
  /// than one at a time, such as one for a preview.
  int renderer = 0;

  /// Whether the frame holds display values. It holds linear light in Season
  /// Two while [LastPass.look] has `Render - Extended Range`.
  bool displayValues = false;

  /// The exponent of the player's brightness on display values, 1 for none.
  double brightness = 1;

  /// The time since this renderer's frame before, 0 for its first one.
  double seconds = 0;
}

/// A mod's last pass. It draws each finished frame once more, before the
/// display shows it.
final class LastPass {
  const LastPass({
    required this.program,
    required this.block,
    this.look = const {},
    this.peak = 1,
  });

  LastPass.fromJson(Map<String, Object?> j)
    : program = j['program']! as String,
      block = j['block']! as String,
      look = (j['look']! as Map).cast(),
      peak = (j['peak']! as num).toDouble();

  /// The fragment program, a file of the mod's `shaders/` such as
  /// `hdr/output.frag`. It reads the frame as `source` with the sampler `s0`
  /// and writes extended sRGB, in which 1 is white.
  final String program;

  /// The program's block of values.
  final String block;

  /// The render options that the frames get while the pass draws, such as
  /// `Render - Extended Range`.
  final Map<String, String> look;

  /// The brightest value over white that the pass draws, for the log.
  final double peak;

  Map<String, Object?> toJson() => {
    'program': program,
    'block': block,
    'look': look,
    'peak': peak,
  };
}
