// The graphics options the launcher and the F1 panel offer: S2's render
// prefs as the game's Options menu lists them (Menu_Options.lua's
// ListToggles), each value the pref's own.
import 'package:flutter/material.dart';

/// One graphics option: its pref key, its label and its choices (value,
/// label); a null value is the option's default (the game's prefs, else
/// the exe's).
class GraphicsOption {
  const GraphicsOption(this.key, this.label, this.choices);
  final String key, label;
  final List<(int?, String)> choices;
}

/// S2's options. Ambient occlusion's Low (preset 4: quarter size, 2 × 2
/// layers) is left out until its path is built (HbaoSettings).
const graphicsOptions = [
  GraphicsOption('Render - HBAO Platform Preset', 'Ambient Occlusion', [
    (null, 'Default'),
    (3, 'Off'),
    (5, 'Medium'),
    (6, 'High'),
    (7, 'Ultra'),
  ]),
  // The player's own setting (RenderPrefs.hbaoWork): the default works at
  // half the view's size from 1800 lines up.
  GraphicsOption('Render - HBAO Work Size', 'Ambient Occlusion Detail', [
    (null, 'Default'),
    (1, 'Full Size'),
    (2, 'Half Size'),
  ]),
  // The player's own setting (RenderPrefs.renderScale): the 3D view worked
  // out at a share of its size and scaled up under the UI.
  GraphicsOption('Render - Scale', 'Render Scale', [
    (null, '100 %'),
    (85, '85 %'),
    (75, '75 %'),
    (67, '67 %'),
    (50, '50 %'),
  ]),
  // The player's own setting (RenderPrefs.shadowEdges): S1's shadow edges
  // by a smooth filter or by the exe's rotated taps.
  GraphicsOption('Render - Shadow Edges', 'Shadow Edges', [
    (null, 'Smooth'),
    (1, 'Original'),
  ]),
  // The player's own setting (RenderPrefs.smoothFar): the world's textures
  // in the distance by the nearest texel or by the mean of several.
  GraphicsOption('Render - Distant Textures', 'Distant Textures', [
    (null, 'Default'),
    (0, 'Original'),
    (1, 'Detailed'),
  ]),
  GraphicsOption('Render - DOF Quality', 'Depth of Field', [
    (null, 'Default'),
    (0, 'Off'),
    (1, 'Low'),
    (2, 'Medium'),
    (3, 'High'),
  ]),
  GraphicsOption('Render - Bokeh Quality', 'Bokeh', [
    (null, 'Default'),
    (0, 'Off'),
    (2, 'Low'),
    (3, 'High'),
  ]),
];

/// The options as a column of labelled dropdowns: [value] gives each key's
/// current choice, [onChanged] (null: read-only) sets one.
class GraphicsOptionsView extends StatelessWidget {
  const GraphicsOptionsView({
    super.key,
    required this.value,
    this.onChanged,
    this.dense = false,
  });
  final int? Function(String key) value;
  final void Function(String key, int? value)? onChanged;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final label = dense ? text.bodySmall : text.labelLarge;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final o in graphicsOptions)
          Row(
            children: [
              SizedBox(
                width: dense ? 120 : 150,
                child: Text(o.label, style: label),
              ),
              DropdownButton<int?>(
                key: Key('graphics:${o.key}'),
                isDense: dense,
                style: dense ? text.bodySmall : null,
                value: switch (value(o.key)) {
                  final v when o.choices.any((c) => c.$1 == v) => v,
                  _ => null,
                },
                onChanged: onChanged == null
                    ? null
                    : (v) => onChanged!(o.key, v),
                items: [
                  for (final (v, name) in o.choices)
                    DropdownMenuItem(value: v, child: Text(name)),
                ],
              ),
            ],
          ),
      ],
    );
  }
}
