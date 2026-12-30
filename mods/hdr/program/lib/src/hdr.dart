import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lectern_mod/lectern_mod.dart';

import 'hdr_options.dart';
import 'hdr_rows.dart';
import 'hdr_setup.dart';

/// The HDR output that follows from the display and the player's options.
final class Hdr extends Player with HdrOptions {
  /// The values of the last pass by renderer.
  final _outputs = <int, _Output>{};

  /// The values that decide the range of the window.
  (bool, bool, double, double) get _range => (active, on, peakOption, white);

  /// [_range] after the last change.
  late (bool, bool, double, double) _known;

  @override
  bool get drawsLast => true;

  @override
  void start() => _known = _range;

  @override
  void optionsChanged() {
    final before = _known, now = _known = _range;
    if (now != before) _askForRange();
  }

  @override
  void displayChanged() {
    // The last pass reads the peak at each frame. The window changes its range
    // only when HDR itself comes or goes.
    final before = _known, now = _known = _range;
    if (now.$1 != before.$1) _askForRange();
  }

  void _askForRange() {
    final hdr = display.canShowHdr && on;
    showRange(
      DisplayRange(
        hdr: hdr,
        headroom: hdr ? display.headroom : 0,
        paperWhite: white,
        peak: display.nits ? peakOption : 0,
      ),
    );
  }

  @override
  List<SettingRow> settings(String tab) =>
      tab == 'display' && display.canShowHdr ? hdrRows(this) : const [];

  HdrSetup? _setup;

  @override
  void openSetup() {
    _setup = HdrSetup(this);
    openPage('setup');
  }

  @override
  Map<String, Map<String, Object>> page(String name) =>
      _setup?.values ?? const {};

  @override
  void pageInput(String name, PageInput input) => _setup?.take(input);

  @override
  LastPass? get lastPass => active
      ? LastPass(
          program: 'hdr/output.frag',
          block: 'FrameOutput',
          look: {
            'Render - Extended Range': '1',
            'Render - Particle Gain': '$particleGain',
          },
          peak: peak,
        )
      : null;

  @override
  Uint8List? drawFrame(Frame frame) {
    if (!active) return null;
    // alloc-cold: the first frame of a renderer
    final output = _outputs[frame.renderer] ??= _Output();
    return output.next(this, frame);
  }

  @override
  void rendererClosed(int renderer) => _outputs.remove(renderer);
}

/// The values of the last pass in one renderer.
final class _Output {
  /// The block `FrameOutput` of shaders/hdr/output.frag. It holds the
  /// brightness's exponent, the kind of the frame's values, the peak over
  /// paper white, the switch that leaves out the curve and the black level.
  final _values = Float32List(8);
  late final _bytes = _values.buffer.asUint8List();

  /// The peak in use, which eases to a new value over half a second.
  double _peak = -1;

  Uint8List next(Hdr hdr, Frame frame) {
    final target = hdr.peak;
    final capture = hdr.capturePeak != null;
    _peak = _peak < 0 || capture
        ? target
        : _peak + (target - _peak) * math.min(1, frame.seconds / 0.5);
    _values
      ..[0] = frame.brightness
      ..[1] = frame.displayValues ? 1 : 0
      ..[2] = _peak
      ..[3] = _peak <= 0 ? 1 : 0
      ..[4] = capture ? 0 : hdr.black;
    return _bytes;
  }
}
