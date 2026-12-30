/// The display that shows Lectern's window.
final class Display {
  const Display({
    this.lines = 1080,
    this.nits = false,
    this.canShowHdr = false,
    this.headroom = 1,
    this.headroomNow = 1,
    this.paperWhite = 203,
    this.peak = 1000,
    this.offscreen = false,
    this.capturePeak,
  });

  Display.fromJson(Map<String, Object?> j)
    : lines = j['lines']! as int,
      nits = j['nits']! as bool,
      canShowHdr = j['canShowHdr']! as bool,
      headroom = (j['headroom']! as num).toDouble(),
      headroomNow = (j['headroomNow']! as num).toDouble(),
      paperWhite = (j['paperWhite']! as num).toDouble(),
      peak = (j['peak']! as num).toDouble(),
      offscreen = j['offscreen']! as bool,
      capturePeak = (j['capturePeak'] as num?)?.toDouble();

  /// The height of the screen in its own pixels.
  final int lines;

  /// Whether the system gives the brightness in nits, as Windows and Linux
  /// do. macOS gives it relative to its own white, as [headroom].
  final bool nits;

  /// Whether the display and the system can show HDR now.
  final bool canShowHdr;

  /// The brightest value over white that the display could show and the one
  /// that the system grants now, 1 for white. macOS only.
  final double headroom, headroomNow;

  /// The brightness of white in content that is not HDR and the display's
  /// highest brightness, in nits. Windows and Linux only.
  final double paperWhite, peak;

  /// Whether the run draws into files, as a capture does, and not into the
  /// window.
  final bool offscreen;

  /// The peak over white that a capture asks for, or null for one in the
  /// usual range. 0 asks for the values without a curve toward a peak.
  final double? capturePeak;

  Map<String, Object?> toJson() => {
    'lines': lines,
    'nits': nits,
    'canShowHdr': canShowHdr,
    'headroom': headroom,
    'headroomNow': headroomNow,
    'paperWhite': paperWhite,
    'peak': peak,
    'offscreen': offscreen,
    'capturePeak': capturePeak,
  };
}

/// The range that a mod asks the window to show.
final class DisplayRange {
  const DisplayRange({
    required this.hdr,
    required this.headroom,
    required this.paperWhite,
    required this.peak,
  });

  DisplayRange.fromJson(Map<String, Object?> j)
    : hdr = j['hdr']! as bool,
      headroom = (j['headroom']! as num).toDouble(),
      paperWhite = (j['paperWhite']! as num).toDouble(),
      peak = (j['peak']! as num).toDouble();

  final bool hdr;

  /// The brightest value over white that the window holds, 0 without HDR.
  final double headroom;

  /// White and the peak in nits, for a display of [Display.nits].
  final double paperWhite, peak;

  Map<String, Object?> toJson() => {
    'hdr': hdr,
    'headroom': headroom,
    'paperWhite': paperWhite,
    'peak': peak,
  };
}
