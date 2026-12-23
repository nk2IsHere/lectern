// The editor of the look beside the running game. Its values reach the frames
// while a slider moves.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:mcsm_look/mcsm_look.dart' show FrameLooks;
import 'package:mcsm_ui/mcsm_ui.dart' show UiToolHost;
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';

import 'field_rows.dart';
import 'look_edits.dart';
import 'look_fields.dart';

/// The editor over the look's files in [folder] with the edits in [file].
class LookEditor extends StatefulWidget {
  const LookEditor({
    super.key,
    required this.host,
    required this.folder,
    required this.file,
  });
  final UiToolHost host;
  final String folder, file;

  @override
  State<LookEditor> createState() => _LookEditorState();
}

class _LookEditorState extends State<LookEditor> {
  late final _edits = LookEdits(widget.file, changed: widget.host.refreshLook);
  late final List<String> _moods = _listMoods();
  EditTarget _target = EditTarget.scene;
  final _open = <String>{'Sun'};
  final _scroll = ScrollController();

  UiToolHost get _host => widget.host;

  @override
  void dispose() {
    _edits.flush();
    _scroll.dispose();
    super.dispose();
  }

  List<String> _listMoods() {
    try {
      return [
        for (final f in Directory('${widget.folder}/moods').listSync())
          if (f.uri.pathSegments.last case final n when n.endsWith('.yml'))
            n.substring(0, n.length - 4),
      ]..sort();
    } on FileSystemException {
      return const [];
    }
  }

  String _read(String file) =>
      File('${widget.folder}/$file').readAsStringSync();

  void _change(VoidCallback f) => setState(f);

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xF0181A1F),
    child: ValueListenableBuilder(
      valueListenable: _host.scene,
      builder: (context, scene, _) => _panel(context, scene),
    ),
  );

  Widget _panel(BuildContext context, String? scene) {
    final on = _host.options.prefs[FrameLooks.key] == vibrantId;
    LookLayers? layers;
    String? problem;
    if (scene != null) {
      try {
        layers = LookLayers.read(
          _read,
          scene,
          displayValues: _host.displayValues,
          edits: _edits.text,
        );
      } on FormatException catch (e) {
        problem = e.message;
      } on FileSystemException catch (e) {
        problem = '${e.path}: ${e.message}';
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(scene, on),
        if (problem != null) _note(problem),
        if (scene == null) _note('No 3D scene is on the screen.'),
        if (scene != null && !on) _note('The frame shows the original look.'),
        if (layers != null) ...[
          _names(scene!, layers),
          Expanded(child: _groups(scene, layers)),
          _footer(scene, layers),
        ],
      ],
    );
  }

  static const _small = TextStyle(fontSize: 11, color: Color(0xFF8D95A3));

  Widget _note(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
    child: Text(text, style: _small.copyWith(color: const Color(0xFFF2C46D))),
  );

  Widget _button(
    IconData icon,
    String tooltip,
    VoidCallback? onPressed, {
    bool lit = false,
  }) => IconButton(
    iconSize: 18,
    visualDensity: VisualDensity.compact,
    tooltip: tooltip,
    color: lit ? const Color(0xFF7BD88F) : null,
    onPressed: onPressed,
    icon: Icon(icon),
  );

  Widget _header(String? scene, bool on) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 6, 4, 4),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Look Editor', style: TextStyle(fontSize: 14)),
              Text(scene ?? '', overflow: TextOverflow.ellipsis, style: _small),
            ],
          ),
        ),
        _button(
          on ? Icons.visibility : Icons.visibility_off,
          on ? 'Show the original look' : 'Show the new look',
          () => _change(
            () => _host.options.setPref(FrameLooks.key, on ? null : vibrantId),
          ),
          lit: on,
        ),
        _button(
          _host.paused ? Icons.play_arrow : Icons.pause,
          _host.paused ? 'Go on with the game' : 'Hold the game',
          () => _change(() => _host.paused = !_host.paused),
        ),
        _button(
          Icons.undo,
          'Undo',
          _edits.canUndo ? () => _change(_edits.undo) : null,
        ),
        _button(Icons.close, 'Close', _host.close),
      ],
    ),
  );

  Widget _names(String scene, LookLayers layers) {
    final text = Theme.of(context).textTheme.bodySmall!.copyWith(fontSize: 12);
    final mood = layers.mood;
    final n = mood == null ? 0 : LookLayers.scenesOf(_read, mood);
    final target = mood == null ? EditTarget.scene : _target;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SizedBox(
                width: 128,
                child: Text('Mood', style: TextStyle(fontSize: 12)),
              ),
              Expanded(
                child: DropdownButton<String>(
                  key: const ValueKey('mood'),
                  value: _moods.contains(mood) ? mood : null,
                  hint: Text('None', style: text),
                  isDense: true,
                  isExpanded: true,
                  style: text,
                  items: [
                    for (final m in _moods)
                      if (m != 'default')
                        DropdownMenuItem(value: m, child: Text(_named(m))),
                  ],
                  onChanged: (m) => _change(() {
                    _edits.begin();
                    _edits.set(EditTarget.scene, scene, 'mood', m);
                  }),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SegmentedButton<EditTarget>(
            showSelectedIcon: false,
            style: ButtonStyle(
              visualDensity: VisualDensity.compact,
              textStyle: WidgetStatePropertyAll(text),
            ),
            segments: [
              const ButtonSegment(
                value: EditTarget.scene,
                label: Text('This Scene'),
                tooltip: 'The sliders change this scene alone.',
              ),
              ButtonSegment(
                value: EditTarget.mood,
                enabled: mood != null,
                label: Text(n > 1 ? 'Whole Mood ($n Scenes)' : 'Whole Mood'),
                tooltip: 'The sliders change every scene with this mood.',
              ),
            ],
            selected: {target},
            onSelectionChanged: (s) => _change(() => _target = s.first),
          ),
        ],
      ),
    );
  }

  /// The name of a mood's file in words.
  static String _named(String mood) => [
    for (final w in mood.split('_'))
      if (w.isNotEmpty) '${w[0].toUpperCase()}${w.substring(1)}',
  ].join(' ');

  Widget _groups(String scene, LookLayers layers) {
    final target = layers.mood == null ? EditTarget.scene : _target;
    final name = target == EditTarget.scene ? scene : layers.mood!;
    final values = target == EditTarget.scene
        ? layers.values()
        : layers.values((l) => l.kind != LookLayerKind.scene);
    final shown = target == EditTarget.scene ? values : layers.values();
    final baked = _host.displayValues;
    final relit = values['relight.sun']?.$1 != null;
    RowEdit edit(LookField f) => RowEdit(
      value: values[f.key]?.$1,
      edited: switch (values[f.key]?.$2) {
        final LookLayer l =>
          l.edited &&
              (l.kind == LookLayerKind.scene) == (target == EditTarget.scene),
        null => false,
      },
      covered:
          target == EditTarget.mood &&
          shown[f.key]?.$2.kind == LookLayerKind.scene,
      begin: _edits.begin,
      set: (v) => _change(() => _edits.set(target, name, f.key, v)),
      reset: () => _change(() => _edits.remove(target, name, f.key)),
    );
    void sun(Object? v) => _change(() {
      _edits.begin();
      _edits.set(target, name, 'relight.sun', v);
    });
    return Scrollbar(
      controller: _scroll,
      child: ListView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        children: [
          if (baked) ...[
            Text(
              relit
                  ? 'A new sun and sky light this scene.'
                  : 'This scene has the light that the original game baked '
                        'into its textures. The sun, the shade and the air act '
                        'once it has a new sun.',
              style: _small,
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => sun(relit ? null : const [3.0, 2.4, 1.7]),
                child: Text(
                  relit ? 'Go Back to the Baked Light' : 'Add a New Sun',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
          ],
          for (final g in lookGroups)
            _group(g, [
              for (final f in g.fields)
                if (f.usedIn(baked: baked))
                  FieldRow(f, edit(f), key: ValueKey(f.key)),
            ]),
        ],
      ),
    );
  }

  Widget _group(LookGroup g, List<Widget> rows) {
    final open = _open.contains(g.title);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () =>
              _change(() => open ? _open.remove(g.title) : _open.add(g.title)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Icon(open ? Icons.expand_more : Icons.chevron_right, size: 18),
                const SizedBox(width: 4),
                Text(
                  g.title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (open) ...rows,
        const Divider(height: 1),
      ],
    );
  }

  Widget _footer(String scene, LookLayers layers) {
    final target = layers.mood == null ? EditTarget.scene : _target;
    final name = target == EditTarget.scene ? scene : layers.mood!;
    final n = _edits.countOf(target, name);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(switch (n) {
                  0 => 'No changes here',
                  1 => '1 change here',
                  _ => '$n changes here',
                }, style: _small),
              ),
              TextButton(
                onPressed: n == 0
                    ? null
                    : () => _change(() {
                        _edits.begin();
                        _edits.clear(target, name);
                      }),
                child: const Text('Reset', style: TextStyle(fontSize: 12)),
              ),
              TextButton(
                onPressed: _edits.isEmpty
                    ? null
                    : () => Clipboard.setData(ClipboardData(text: _edits.text)),
                child: const Text('Copy All', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          SelectableText('Saved in ${widget.file}', style: _small),
        ],
      ),
    );
  }
}
