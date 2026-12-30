// The HDR mod as Lectern runs it: its rows, its orders to the window, its setup
// page and the values of its last pass.
import 'dart:typed_data';

import 'package:hdr_program/src/extended_srgb.dart';
import 'package:hdr_program/src/hdr.dart';
import 'package:hdr_program/src/hdr_options.dart';
import 'package:lectern_mod/host.dart';
import 'package:test/test.dart';

/// Lectern with the player's options.
final class _Lectern implements PlayerOrders {
  _Lectern() {
    host = PlayerHost.direct(
      Hdr.new,
      this,
      folders: const ModFolders(own: '.', data: '.', cache: '.'),
      log: fail,
    );
  }

  late final PlayerHost host;
  final options = <String, String>{};
  final ranges = <String>[];
  String? page;

  void set(String name, String? value) => setOption(name, value);

  @override
  void setOption(String name, String? value) {
    value == null ? options.remove(name) : options[name] = value;
    host.options(options);
  }

  @override
  void showRange(DisplayRange r) =>
      ranges.add('${r.hdr} ${r.headroom} ${r.paperWhite} ${r.peak}');
  @override
  void pipelineStatesChanged() {}
  @override
  void ended(String reason) {}
  @override
  void toolChanged() {}
  @override
  void copyText(String text) {}
  @override
  void refreshLook() {}
  @override
  void wakeAfter(Duration delay) {}
  @override
  void openPage(String name) => page = name;
  @override
  void closePage() => page = null;
  @override
  void lastPassChanged() {}

  List<String> get rows => [for (final r in host.settings('display')) r.id];
  T row<T extends SettingRow>(String id) =>
      host.settings('display').firstWhere((r) => r.id == id) as T;

  /// The block of the last pass in [renderer], or null for a plain copy.
  List<double>? draw(
    int renderer, {
    bool displayValues = false,
    double brightness = 1,
    double seconds = 0,
  }) {
    final size = host.drawFrame(
      renderer,
      displayValues: displayValues,
      brightness: brightness,
      seconds: seconds,
    );
    if (size == 0) return null;
    return [...Float32List.sublistView(host.frameValues, 0, size)];
  }
}

const _mac = Display(canShowHdr: true, headroom: 4, headroomNow: 2);
const _tv = Display(nits: true, canShowHdr: true, paperWhite: 200, peak: 1000);

void main() {
  late _Lectern lectern;
  setUp(() => lectern = _Lectern());
  tearDown(() => lectern.host.leave());

  test('the rows show only for a display that has HDR, all with HDR on', () {
    expect(lectern.rows, isEmpty);
    lectern.host.display(_mac);
    expect(lectern.rows, ['hdr']);
    expect(lectern.host.settings('audio'), isEmpty);
    lectern.row<ChoiceRow>('hdr').onChanged(1);
    expect(lectern.options, {hdrOption: '1'});
    const all = ['hdr', 'hdrPeak', 'hdrBlack', 'hdrParticles', 'hdrSetup'];
    expect(lectern.rows, all);
    lectern.host.display(_tv);
    expect(lectern.rows, [...all]..insert(2, 'paperWhite'));
  });

  test('the sliders set the options in the units of the display', () {
    lectern
      ..host.display(_tv)
      ..set(hdrOption, '1');
    final peak = lectern.row<SliderRow>('hdrPeak');
    expect((peak.text, peak.value, peak.step), ('1000 nits', 0.0625, 0.01));
    peak.onChanged(0.5);
    lectern.row<SliderRow>('paperWhite').onChanged(0.5);
    lectern.row<SliderRow>('hdrBlack').onChanged(0.75);
    lectern.row<SliderRow>('hdrParticles').onChanged(1);
    expect(lectern.options, {
      hdrOption: '1',
      peakOptionName: '5200',
      whiteOption: '290',
      blackOption: '50',
      particlesOption: '800',
    });
    lectern.row<SliderRow>('hdrBlack').onChanged(0.5);
    lectern.row<SliderRow>('hdrParticles').onChanged(3 / 7);
    expect(lectern.options.keys, [hdrOption, peakOptionName, whiteOption]);
    lectern.host.display(_mac);
    lectern.row<SliderRow>('hdrPeak').onChanged(0.2);
    expect(lectern.options[peakOptionName], '40');
    expect(lectern.row<SliderRow>('hdrPeak').text, '40 %');
  });

  test('the window gets a range only when HDR or its values change', () {
    lectern.host.display(_mac);
    expect(lectern.ranges, isEmpty);
    lectern.set(hdrOption, '1');
    expect(lectern.ranges, ['true 4.0 203.0 0.0']);
    lectern
      ..set(particlesOption, '200')
      ..host.display(
        const Display(canShowHdr: true, headroom: 4, headroomNow: 3),
      );
    expect(lectern.ranges, hasLength(1));
    lectern.host.display(const Display());
    expect(lectern.ranges.last, 'false 0.0 203.0 0.0');
    lectern.host.display(_tv);
    lectern.set(whiteOption, '300');
    expect(lectern.ranges.last, 'true 1.0 300.0 1000.0');
  });

  test('the last pass draws while HDR is on and gives its render options', () {
    lectern.host.display(_mac);
    expect(lectern.host.lastPass, isNull);
    expect(lectern.draw(0), isNull);
    lectern.set(hdrOption, '1');
    final pass = lectern.host.lastPass!;
    expect(
      (pass.program, pass.block, pass.peak),
      ('hdr/output.frag', 'FrameOutput', 2.0),
    );
    expect(pass.look, {
      'Render - Extended Range': '1',
      'Render - Particle Gain': '4.0',
    });
    lectern.set(blackOption, '-50');
    expect(lectern.draw(0, displayValues: true, brightness: 0.5), [
      0.5, 1, 2, 0, -0.5, 0, 0, 0, //
    ]);
  });

  test('the peak eases to a new value over half a second in each renderer', () {
    lectern
      ..host.display(_mac)
      ..set(hdrOption, '1');
    double peak(int renderer, double seconds) =>
        lectern.draw(renderer, seconds: seconds)![2];
    expect(peak(1, 0), 2);
    lectern.host.display(
      const Display(canShowHdr: true, headroom: 8, headroomNow: 6),
    );
    expect(peak(1, 0), 2);
    expect(peak(1, 0.125), 3);
    expect(peak(1, 0.25), 4.5);
    expect(peak(1, 9), 6);
    // A new renderer starts at the peak of the moment.
    expect(peak(2, 0), 6);
    lectern.host.rendererClosed(1);
    expect(peak(1, 0), 6);
  });

  test('a capture has the peak that it asks for, without the options', () {
    lectern.host.display(const Display(offscreen: true));
    expect(lectern.host.lastPass, isNull);
    lectern.host.display(const Display(offscreen: true, capturePeak: 2.5));
    lectern.set(blackOption, '80');
    expect(lectern.draw(0)!.take(5), [1, 0, 2.5, 0, 0]);
    // A peak of 0 leaves out the curve.
    lectern.host.display(const Display(offscreen: true, capturePeak: 0));
    expect(lectern.draw(0)!.take(5), [1, 0, 0, 1, 0]);
  });

  group('the setup', () {
    Map<String, Object> at(String item) => lectern.host.page('setup')[item]!;
    void press(String action, [Object? value]) =>
        lectern.host.pageInput('setup', PageInput('', action, value));

    void open(Display display) {
      lectern
        ..host.display(display)
        ..set(hdrOption, '1');
      lectern.row<ButtonRow>('hdrSetup').onPressed();
      expect(lectern.page, 'setup');
    }

    test('goes through its three steps and closes after the last', () {
      open(_tv);
      expect(at('logo')['mask'], closeTo(srgbEncode(5), 1e-12));
      expect(at('logo')['field'], closeTo(srgbEncode(50), 1e-12));
      press('slide', 0.5);
      expect(lectern.options[peakOptionName], '5200');
      expect(at('slider')['value'], 0.5);
      press('next');
      expect(at('step')['white'], isTrue);
      press('slide', 0.5);
      expect(lectern.options[whiteOption], '290');
      press('next');
      expect((at('step')['white'], at('step')['next']), (false, 'Done'));
      expect(at('logo')['mask'], 3 / 255);
      press('slide', 1.0);
      expect(at('logo')['mask'], greaterThan(3 / 255));
      expect(at('logo')['field'], 0);
      press('next');
      expect(lectern.page, isNull);
    });

    test('goes back by Escape and starts anew when it opens again', () {
      open(_mac);
      press('next');
      expect(at('slider')['shown'], isFalse, reason: 'white is the system\'s');
      press(PageInput.back);
      expect(at('slider')['shown'], isTrue);
      press(PageInput.back);
      expect(lectern.page, isNull);
      open(_mac);
      expect(at('step')['next'], 'Next');
    });
  });

  test('the black level keeps black and white and moves the foot', () {
    expect(blackLevel(0.3, 0), 0.3);
    expect(blackLevel(0, 1), 0);
    expect(blackLevel(1, 1), 1);
    expect(blackLevel(2, -1), 2);
    expect(blackLevel(3 / 255, 1), greaterThan(0.09));
    expect(blackLevel(3 / 255, -1), lessThan(0.002));
    expect(blackLevel(0.8, 1), closeTo(0.8, 0.001));
    expect(srgbEncode(0.5), closeTo(0.7353569830524495, 1e-12));
    expect(srgbEncode(-0.5), closeTo(-0.7353569830524495, 1e-12));
  });
}
