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
  });
  final String agent, scene, text;
  final double sx, sy;

  /// The projected Selectable box's bounds, if the agent has one.
  final ({double left, double top, double right, double bottom})? box;

  /// "Text Color" (r, g, b, a), if set.
  final List<double>? color;

  /// It is the rollover agent.
  final bool selected;
}

class OverlayModel {
  OverlayModel(this.texts, {this.timer, this.fade, this.paused = false});
  final List<OverlayText> texts;

  /// `1 − time/length` of the controller playing `ui_dialog_timer.chore`.
  final double? timer;

  /// `ui_overlay`'s fade colour (r, g, b, a) while it is visible.
  final List<double>? fade;

  /// `ui_overlay_textPaused` is visible.
  final bool paused;
}

final _visible = symbolOfLua('Runtime: Visible');
final _text = symbolOfLua('Text String');
final _color = symbolOfLua('Text Color');
final _background = symbolOfLua('Text Background Color');

List<double>? _colorOf(Object? v) => v is List && v.length >= 4
    ? [for (final c in v.take(4)) (c as num).toDouble()]
    : null;

/// The overlay as of now.
OverlayModel overlayOf(GameSession s) {
  bool shown(GameAgent a) =>
      a.alive && s.agentProps(a.name).get(_visible)?.value != false;
  final texts = <OverlayText>[];
  for (final sc in s.scenes.active) {
    if (sc.hidden || !sc.name.toLowerCase().startsWith('ui_')) continue;
    final cam = sc.camera;
    if (cam == null) continue;
    for (final a in sc.agents) {
      if (!shown(a)) continue;
      final props = s.agentProps(a.name);
      final raw = props.get(_text)?.value;
      if (raw is! String || raw.isEmpty) continue;
      // Lua strings hold the text's UTF-8 bytes.
      final t = utf8.decode(latin1.encode(raw), allowMalformed: true);
      final p = worldToScreen(s, cam, a.world.$1);
      if (p == null || p.z <= 0) continue;
      final b = selectableBox(s, a);
      ({double left, double top, double right, double bottom})? box;
      if (b != null) {
        final pts = [
          for (final c in worldCorners(a, b)) ?worldToScreen(s, cam, c),
        ];
        if (pts.isNotEmpty) {
          box = (
            left: pts.map((q) => q.x).reduce((x, y) => x < y ? x : y),
            top: pts.map((q) => q.y).reduce((x, y) => x < y ? x : y),
            right: pts.map((q) => q.x).reduce((x, y) => x > y ? x : y),
            bottom: pts.map((q) => q.y).reduce((x, y) => x > y ? x : y),
          );
        }
      }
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
    timer: timer,
    fade: fade,
    paused: paused != null && shown(paused) && !paused.scene.hidden,
  );
}
