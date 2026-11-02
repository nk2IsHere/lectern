import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/platform/viewport.dart';

void main() {
  const a169 = 16 / 9;

  test('16:9 within 0.01 fills the window (0x489720)', () {
    expect(
      screenRect(const Size(1280, 720), 1, aspect: a169, force: true),
      const Rect.fromLTWH(0, 0, 1280, 720),
    );
    expect(
      screenRect(const Size(1283, 720), 1, aspect: a169, force: true),
      const Rect.fromLTWH(0, 0, 1283, 720),
    );
  });

  test('episodes: letterbox and pillarbox, centred, as the exe '
      '(VM 1: 1024×768 → 1024×576, 1280×800 → 1280×720, '
      '2560×1080 → 1920×1080)', () {
    expect(
      screenRect(const Size(1024, 768), 1, aspect: a169, force: true),
      const Rect.fromLTWH(0, 96, 1024, 576),
    );
    expect(
      screenRect(const Size(1280, 800), 1, aspect: a169, force: true),
      const Rect.fromLTWH(0, 40, 1280, 720),
    );
    expect(
      screenRect(const Size(2560, 1080), 1, aspect: a169, force: true),
      const Rect.fromLTWH(320, 0, 1920, 1080),
    );
    // Logical pixels at a pixel ratio: the device is the window × ratio.
    expect(
      screenRect(const Size(512, 384), 2, aspect: a169, force: true),
      const Rect.fromLTWH(0, 48, 512, 288),
    );
  });

  test('menus: the window\'s own aspect fills it; without the force flag '
      'any aspect fills it', () {
    expect(
      screenRect(const Size(1024, 768), 1, aspect: 1024 / 768, force: true),
      const Rect.fromLTWH(0, 0, 1024, 768),
    );
    expect(
      screenRect(const Size(1024, 768), 1, aspect: a169, force: false),
      const Rect.fromLTWH(0, 0, 1024, 768),
    );
  });
}
