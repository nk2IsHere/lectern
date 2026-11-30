// The reticle of both seasons in S2's look, the mirror of the hidden
// ui_reticle scene. Reticle.lua and ReticleVerb.lua place the reticle on
// the object under it, set the object's name and the verbs of its buttons,
// and their chores show, fade and swap them. The screen draws each agent
// that the scene draws as its mesh in S2's look and each text with its
// text alpha, so a verb's label fades out as the game fades it.
import 'package:flutter/widgets.dart';

import 'package:mcsm_ui/mcsm_ui.dart';
import '../present/mirror_screen.dart';
import 'scene_screen.dart';

const _reticle = SceneScreen('reticle');

/// The widget of the screen `reticle`.
Widget reticleScreen(UiScreenContext c) => mirrorScreen(c, _reticle);
