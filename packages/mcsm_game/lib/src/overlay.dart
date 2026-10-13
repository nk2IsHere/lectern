// The overlay model (spec "Overlay model"): read-only state for the player's
// plain-widget overlay — the shown UI scenes' visible text agents placed
// through their scene's camera, the dialog timer and the screen fade. It
// decides nothing.
import 'dart:convert';

import 'lua/objects.dart' show symbolOfLua;

import 'api/rest.dart' show worldToScreen;
import 'api/selectable.dart' show selectableBox, worldCorners;
import 'scenes.dart';
import 'session.dart';

/// A text agent on screen. Positions are normalized to the render area
/// (top-left origin).
class OverlayText {
  OverlayText({
    required this.agent,
    required this.scene,
    required this.text,
    required this.sx,
    required this.sy,
    this.box,
    this.color,
    this.selected = false,
    this.align = 2,
  });
  final String agent, scene, text;

  /// "Text Alignment Horizontal": 1 left, 2 centred, 3 right on the agent's
  /// position (EnumHTextAlignmentType; the order None, Left Justified,
  /// Centered, Right Justified of the exe's name table, INFERRED).
  final int align;
  final double sx, sy;

  /// The projected Selectable box's bounds, if the agent has one.
  final ({double left, double top, double right, double bottom})? box;

  /// "Text Color" (r, g, b, a), if set.
  final List<double>? color;

  /// It is the rollover agent.
  final bool selected;
}

/// A shown mesh agent of a UI scene without text (the reticle's cursor,
/// rings and verb backings): the player has no UI-scene renderer, so it
/// draws these as marks.
class OverlayMark {
  OverlayMark({
    required this.agent,
    required this.scene,
    required this.sx,
    required this.sy,
    this.box,
  });
  final String agent, scene;
  final double sx, sy;
  final ({double left, double top, double right, double bottom})? box;
}

class OverlayModel {
  OverlayModel(
    this.texts, {
    this.marks = const [],
    this.timer,
    this.fade,
    this.paused = false,
  });
  final List<OverlayText> texts;
  final List<OverlayMark> marks;

  /// `1 − time/length` of the controller playing `ui_dialog_timer.chore`.
  final double? timer;

  /// `ui_overlay`'s fade colour (r, g, b, a) while it is visible.
  final List<double>? fade;

  /// `ui_overlay_textPaused` is visible.
  final bool paused;
}

final _visible = symbolOfLua('Runtime: Visible');
final _color = symbolOfLua('Text Color');
final _background = symbolOfLua('Text Background Color');

List<double>? _colorOf(Object? v) => v is List && v.length >= 4
    ? [for (final c in v.take(4)) (c as num).toDouble()]
    : null;

final _align = symbolOfLua('Text Alignment Horizontal');

int _alignOf(Object? v) => switch (v) {
  {'mVal': final int n} when n >= 1 && n <= 3 => n,
  final String s when s.toLowerCase().startsWith('left') => 1,
  final String s when s.toLowerCase().startsWith('right') => 3,
  _ => 2,
};

/// The overlay as of now.
OverlayModel overlayOf(GameSession s) {
  bool shown(GameAgent a) =>
      a.alive && s.agentProps(a.name).get(_visible)?.value != false;
  final texts = <OverlayText>[];
  final marks = <OverlayMark>[];
  for (final sc in s.scenes.active) {
    if (sc.hidden || !sc.name.toLowerCase().startsWith('ui_')) continue;
    final cam = sc.camera;
    if (cam == null) continue;
    ({double left, double top, double right, double bottom})? boxOf(
      GameAgent a,
    ) {
      final b = selectableBox(s, a);
      if (b == null) return null;
      final pts = [
        for (final c in worldCorners(a, b)) ?worldToScreen(s, cam, c),
      ];
      if (pts.isEmpty) return null;
      return (
        left: pts.map((q) => q.x).reduce((x, y) => x < y ? x : y),
        top: pts.map((q) => q.y).reduce((x, y) => x < y ? x : y),
        right: pts.map((q) => q.x).reduce((x, y) => x > y ? x : y),
        bottom: pts.map((q) => q.y).reduce((x, y) => x > y ? x : y),
      );
    }

    for (final a in sc.agents) {
      if (!shown(a) || a.hidden) continue;
      final props = s.agentProps(a.name);
      final raw = s.textOf(a);
      final p = worldToScreen(s, cam, a.world.$1);
      if (p == null || p.z <= 0) continue;
      if (raw.isEmpty) {
        final meshes = a.data.json['meshes'];
        if (meshes is List &&
            meshes.any((m) => m is Map && m['visible'] != false)) {
          marks.add(
            OverlayMark(
              agent: a.name,
              scene: sc.name,
              sx: p.x,
              sy: p.y,
              box: boxOf(a),
            ),
          );
        }
        continue;
      }
      // Lua strings hold the text's UTF-8 bytes.
      final t = utf8.decode(latin1.encode(raw), allowMalformed: true);
      final box = boxOf(a);
      texts.add(
        OverlayText(
          agent: a.name,
          scene: sc.name,
          text: t,
          sx: p.x,
          sy: p.y,
          box: box,
          color: _colorOf(props.get(_color)?.value),
          selected: identical(a, s.rollover),
          align: _alignOf(props.get(_align)?.value),
        ),
      );
    }
  }
  double? timer;
  for (final inst in s.runtime.engine.playing) {
    if (inst.data.name.toLowerCase() != 'ui_dialog_timer.chore') continue;
    final c = inst.controller;
    if (c.length > 0) timer = (1 - c.time / c.length).clamp(0.0, 1.0);
  }
  final fadeAgent = s.scenes.findAgent('ui_overlay');
  final fade = fadeAgent != null && shown(fadeAgent)
      ? _colorOf(s.agentProps('ui_overlay').get(_background)?.value)
      : null;
  final paused = s.scenes.findAgent('ui_overlay_textPaused');
  return OverlayModel(
    texts,
    marks: marks,
    timer: timer,
    fade: fade,
    paused: paused != null && shown(paused) && !paused.scene.hidden,
  );
}
