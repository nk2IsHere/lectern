// The extension point of the renderer's last pass. A build-time mod
// registers a FrameOutput, which may draw each finished frame into its
// presentation copy with a program of its own in place of the copy of the
// back buffer. Without a registered output the renderer copies the back
// buffer as it is.
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:prismarine_render/prismarine_render.dart' show PresentProgram;

/// A build-time mod's last pass of the renderer's picture. It notifies its
/// listeners when [renderPrefs] would give another answer.
abstract class FrameOutput implements Listenable {
  /// True while the output draws the frames. The player's own brightness
  /// filter is then off and [FrameOutputRenderer.next] applies it.
  bool get active;

  /// Returns the player's render options [prefs] as the plan makers take
  /// them while the output draws, such as with RenderPrefs.extendedRangeKey.
  Map<String, String> renderPrefs(Map<String, String> prefs);

  /// The output's state in one renderer. [displayValues] tells that the back
  /// buffer holds display values, as S1's does, rather than linear light.
  FrameOutputRenderer open({required bool displayValues});

  /// Writes what the output keeps of a captured frame beside the PNG file
  /// [path], from the frame's presentation copy [picture].
  Future<void> captured(ui.Image picture, String path) async {}
}

/// A [FrameOutput]'s state in one renderer.
abstract class FrameOutputRenderer {
  /// Returns the program for the next frame, or null for the copy of the
  /// back buffer. [brightness] is the exponent of the player's brightness on
  /// display values, 1 for none.
  PresentProgram? next(double brightness);

  /// Ends the state with its renderer.
  void close() {}
}

/// The output registered in this isolate, if any.
abstract final class FrameOutputs {
  static FrameOutput? _output;

  /// True for runs that render offscreen, such as captures. An output keeps
  /// the plain copy then unless the run asks for its own pictures.
  static bool offscreen = false;

  /// The registered output, or null.
  static FrameOutput? get output => _output;

  /// True while the registered output draws the frames.
  static bool get active => _output?.active ?? false;

  /// Registers [o] in this isolate in place of the one registered before.
  static void register(FrameOutput o) => _output = o;

  /// Returns [prefs] as the registered output gives them to the plan makers.
  static Map<String, String> renderPrefs(Map<String, String> prefs) =>
      _output?.renderPrefs(prefs) ?? prefs;

  /// Removes the output, for a test that runs without it.
  static void clear() => _output = null;
}
