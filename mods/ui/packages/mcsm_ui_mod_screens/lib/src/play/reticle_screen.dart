// The reticle of both seasons in S2's look, drawn from the hidden
// ui_reticle scene, S2's as its mirror and S1's by reticle_verbs.dart. Reticle.lua and ReticleVerb.lua place the reticle on
// the object under it, set the object's name and the verbs of its buttons,
// and their chores show, fade and swap them. The screen draws each agent
// that the scene draws as its mesh in S2's look and each text with its
// text alpha, so a verb's label fades out as the game fades it.
import 'package:flutter/widgets.dart';

import 'package:mcsm_ui/mcsm_ui.dart';
import '../present/mirror_screen.dart';
import 'reticle_verbs.dart';
import 'scene_screen.dart';

const _reticle = SceneScreen('reticle');

/// The widget of the screen `reticle`.
Widget reticleScreen(UiScreenContext c) => c.text('scene', 'season').isNotEmpty
    ? reticleOfOwnVerbs(c)
    : mirrorScreen(c, _reticle, text: verbLabelOf);
