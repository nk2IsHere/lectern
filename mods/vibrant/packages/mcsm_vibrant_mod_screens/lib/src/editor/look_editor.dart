// The editor of the look beside the running game. Its values reach the frames
// while a slider moves.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:mcsm_look/mcsm_look.dart' show FrameLooks;
import 'package:mcsm_ui/mcsm_ui.dart' show UiToolHost;
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';

import 'field_rows.dart';
import 'jump_row.dart';
import 'look_edits.dart';
import 'look_topics.dart';
import 'quick_rows.dart';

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
  late final Map<String, List<String>> _moods = _listMoods();
  EditTarget _target = EditTarget.scene;

  /// The group of moods on show, or null for the one of the scene's mood.
  String? _group;

  /// The topic whose single values show, and whether all of them do.
  String? _open;
  bool _all = false;
  final _scroll = ScrollController();

  UiToolHost get _host => widget.host;

  @override
  void dispose() {
    _edits
      ..hidden = false
      ..flush();
    _scroll.dispose();
    super.dispose();
  }

  /// The moods of the look's folder in their groups.
  Map<String, List<String>> _listMoods() {
    final Set<String> found;
    try {
      found = {
        for (final f in Directory('${widget.folder}/moods').listSync())
          if (f.uri.pathSegments.last case final n when n.endsWith('.yml'))
            n.substring(0, n.length - 4),
      }..removeAll(const ['default', LookLayers.bakedMood]);
    } on FileSystemException {
      return const {};
    }
    final out = {
      for (final MapEntry(:key, :value) in moodGroups.entries)
        key: [
          for (final m in value)
            if (found.remove(m)) m,
        ],
      'Other': found.toList()..sort(),
    };
    return out..removeWhere((_, moods) => moods.isEmpty);
  }

  String _read(String file) =>
      File('${widget.folder}/$file').readAsStringSync();

  void _change(VoidCallback f) => setState(f);

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xF0181A1F),
    child: ListenableBuilder(
      listenable: Listenable.merge([_host.scene, _host.shot, _host.lookEntry]),
      builder: (context, _) => _panel(context, _host.scene.value),
    ),
  );

  Widget _panel(BuildContext context, String? scene) {
    final on = _host.options.prefs[FrameLooks.key] == vibrantId;
    LookLayers? layers;
    String? problem;
    if (scene != null) {
      try {
        _findShot(scene);
        final shown = _shown = _layersOf(_shot ?? scene);
        // The mood is the one on the screen, also that of a shot.
        layers = _target == EditTarget.scene && _shot != null
            ? _layersOf(scene)
            : shown;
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
        JumpRow(_host.jumps),
        if (problem != null) _note(problem),
        if (scene == null) _note('No 3D scene is on the screen.'),
        if (scene != null && !on) _note('The frame shows the original look.'),
        if (layers != null) ...[
          Expanded(child: _body(scene!, layers)),
          _footer(scene, layers),
        ],
      ],
    );
  }

  /// The entry of the shot on the screen, or null for a shot without one, and
  /// the name that a new entry for it gets.
  String? _shot;
  String _newShot = '';

  /// The layers of the frame on the screen.
  LookLayers? _shown;

  LookLayers _layersOf(String name) => LookLayers.read(
    _read,
    name,
    displayValues: _host.displayValues,
    edits: _edits.text,
  );

  void _findShot(String scene) {
    final shots = LookLayers.shotsOf(_read, scene, edits: _edits.text);
    final s = _host.shot.value;
    _shot = s == null
        ? null
        : LookShots.find(shots, s.camera, [...s.at, ...s.toward]);
    // A case of the scene stands where the shot has no entry. The frame can
    // still have the entry of a shot that the person has just removed.
    final on = _host.lookEntry.value;
    if (_shot == null && LookLayers.casesOf(_read, scene).containsKey(on)) {
      _shot = on;
    }
    var n = 1;
    while (shots.containsKey(LookShots.nameOf(scene, '$n'))) {
      n++;
    }
    _newShot = LookShots.nameOf(scene, '$n');
  }

  /// The name under which the edits of [target] stand.
  String _nameOf(EditTarget target, String scene, LookLayers layers) =>
      switch (target) {
        EditTarget.shot => _shot ?? _newShot,
        EditTarget.scene => scene,
        EditTarget.mood => layers.moodEntry!,
      };

  /// Sets [key] of [target], and first the place of a shot without an entry.
  void _set(EditTarget target, String name, String key, Object? value) {
    if (target == EditTarget.shot && _shot == null) {
      final s = _host.shot.value;
      if (s == null) return;
      _edits.place(name, ShotStart(s.camera, s.at, s.toward));
      _shot = name;
    }
    _edits.set(target, name, key, value);
  }

  static const _small = TextStyle(fontSize: 11, color: Color(0xFF8D95A3));
  static const _lit = Color(0xFF7BD88F);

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
    color: lit ? _lit : null,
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
              Text(
                _shot == null || scene == null
                    ? scene ?? ''
                    : '$scene, shot ${_shot!.split('/').last}',
                overflow: TextOverflow.ellipsis,
                style: _small,
              ),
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
        ValueListenableBuilder(
          valueListenable: _host.held,
          builder: (_, held, _) => _button(
            held ? Icons.play_arrow : Icons.pause,
            held ? 'Go on with the game' : 'Hold the game',
            () => _host.hold(!held),
          ),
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

  /// The name of a mood's file in words.
  static String _named(String mood) => [
    for (final w in mood.split('_'))
      if (w.isNotEmpty) '${w[0].toUpperCase()}${w.substring(1)}',
  ].join(' ');

  Widget _chip(
    String text,
    bool on,
    VoidCallback onTap, {
    bool quiet = false,
  }) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(4),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: on && !quiet ? const Color(0xFF2F6F43) : null,
        border: quiet
            ? Border(
                bottom: BorderSide(
                  width: 2,
                  color: on ? _lit : const Color(0x00000000),
                ),
              )
            : Border.all(color: const Color(0xFF454B57)),
        borderRadius: quiet ? null : BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          color: on ? const Color(0xFFFFFFFF) : const Color(0xFFB4BAC5),
        ),
      ),
    ),
  );

  Widget _moodPicker(String scene, String? mood) {
    final own = [
      for (final MapEntry(:key, :value) in _moods.entries)
        if (value.contains(mood)) key,
    ].firstOrNull;
    final group = _group ?? own ?? _moods.keys.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          children: [
            for (final g in _moods.keys)
              _chip(
                g,
                g == group,
                () => _change(() => _group = g),
                quiet: true,
              ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final m in _moods[group] ?? const <String>[])
              _chip(
                _named(m),
                m == mood,
                () => _change(() {
                  _edits.begin();
                  final shot = _target == EditTarget.shot;
                  _set(
                    shot ? EditTarget.shot : EditTarget.scene,
                    shot ? _shot ?? _newShot : scene,
                    'mood',
                    m,
                  );
                }),
              ),
          ],
        ),
      ],
    );
  }

  /// The edited direction of the sun at the start of a drag of the clock.
  Object? _sunFrom;

  /// The clock of the scene on the screen, which makes another light of the
  /// mood.
  Widget _clock(String scene, LookLayers layers) {
    final now = layers.time;
    if (now == null) {
      return const Text('This mood has no time of day.', style: _small);
    }
    final shot = _target == EditTarget.shot;
    final target = shot ? EditTarget.shot : EditTarget.scene;
    final name = shot ? _shot ?? _newShot : scene;
    void begin() {
      _edits.begin();
      _sunFrom = _edits.valueOf(target, name, 'relight.toward');
    }

    void go(LookTime to) => _change(() {
      _set(
        target,
        name,
        'time',
        LookTime.named[to.name] == to ? to.name : to.hour,
      );
      // A sun that the person placed goes on from there, on the same side.
      _edits.remove(target, name, 'light.sun_height');
      if (_sunFrom case final List l) {
        _set(target, name, 'relight.toward', LookTimes.lowered(l, to));
      }
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClockRow(
          key: const ValueKey('Time of Day'),
          time: now,
          edit: RowEdit(
            value: null,
            edited: _edits.valueOf(target, name, 'time') != null,
            covered: false,
            begin: begin,
            set: (_) {},
            reset: () => _change(() {
              _edits
                ..begin()
                ..remove(target, name, 'time');
            }),
          ),
          onChanged: go,
        ),
        Wrap(
          spacing: 6,
          children: [
            for (final MapEntry(:key, :value) in LookTime.named.entries)
              _chip(_named(key), value == now, () {
                begin();
                go(value);
              }),
          ],
        ),
      ],
    );
  }

  // A style of its own takes the place of the theme's font.
  ButtonStyle get _segments => ButtonStyle(
    visualDensity: VisualDensity.compact,
    textStyle: WidgetStatePropertyAll(
      Theme.of(context).textTheme.bodySmall!.copyWith(fontSize: 12),
    ),
  );

  Widget _targets(LookLayers layers) {
    final mood = layers.mood;
    final n = mood == null ? 0 : LookLayers.scenesOf(_read, mood);
    return SegmentedButton<EditTarget>(
      showSelectedIcon: false,
      style: _segments,
      segments: [
        ButtonSegment(
          value: EditTarget.shot,
          enabled: _host.shot.value != null,
          label: const Text('This Shot'),
          tooltip:
              'The mood and the sliders change the scene from this cut to the '
              'next one.',
        ),
        const ButtonSegment(
          value: EditTarget.scene,
          label: Text('Scene'),
          tooltip: 'The mood and the sliders change this scene alone.',
        ),
        ButtonSegment(
          value: EditTarget.mood,
          enabled: mood != null,
          label: Text(n > 1 ? 'Mood ($n)' : 'Mood'),
          tooltip: 'The sliders change every scene with this mood.',
        ),
      ],
      selected: {_targetOf(layers)},
      onSelectionChanged: (s) => _change(() => _target = s.first),
    );
  }

  EditTarget _targetOf(LookLayers layers) => switch (_target) {
    EditTarget.mood when layers.mood == null => EditTarget.scene,
    EditTarget.shot when _host.shot.value == null => EditTarget.scene,
    _ => _target,
  };

  Widget _body(String scene, LookLayers layers) {
    final target = _targetOf(layers);
    final v = _Values(this, layers, target, _nameOf(target, scene, layers));
    final baked = v.baked, relit = v.relit;
    return Scrollbar(
      controller: _scroll,
      child: ListView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        children: [
          _moodPicker(scene, layers.mood),
          const SizedBox(height: 8),
          _clock(scene, layers),
          const SizedBox(height: 10),
          _targets(layers),
          if (_shot != null && target != EditTarget.shot)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'This shot has values of its own, which cover these.',
                style: _small,
              ),
            ),
          const SizedBox(height: 10),
          if (!baked || relit)
            SunPad(v)
          else
            const Text(
              'This scene has the light that the original game baked into its '
              'textures. The sun, the shade and the air act once it has a new '
              'sun.',
              style: _small,
            ),
          if (baked)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () {
                  v
                    ..begin()
                    ..setAll({
                      'relight.sun': relit ? null : const [3.0, 2.4, 1.7],
                    });
                },
                child: Text(
                  relit ? 'Go Back to the Baked Light' : 'Add a New Sun',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
          for (final t in lookTopics) _topic(t, v),
        ],
      ),
    );
  }

  Widget _topic(LookTopic t, _Values v) {
    final open = _open == t.title;
    bool used(String key) => fieldOf(key).usedIn(baked: v.baked);
    final more = t.more.where(used).toList();
    // The changes that no slider of the first level shows.
    final hidden = [
      for (final k in t.keys)
        if (used(k) && v.edited(k)) k,
    ].length;
    return Column(
      key: ValueKey(t.title),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 9),
        InkWell(
          onTap: () => _change(() {
            _open = open ? null : t.title;
            _all = false;
          }),
          child: SizedBox(
            height: 24,
            child: Row(
              children: [
                Text(
                  t.title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                if (hidden > 0)
                  Text(
                    hidden == 1 ? '1 change' : '$hidden changes',
                    style: _small.copyWith(color: _lit),
                  ),
                const SizedBox(width: 8),
                Text(open ? 'Close' : 'Fine Tune', style: _small),
                Icon(
                  open ? Icons.expand_less : Icons.expand_more,
                  size: 18,
                  color: const Color(0xFF8D95A3),
                ),
              ],
            ),
          ),
        ),
        for (final q in t.quick)
          switch (q) {
            final QuickScale s => ScaleRow(s, v, key: ValueKey(s.label)),
            final QuickWarmth w => WarmthRow(w, v, key: ValueKey(w.label)),
            QuickField(:final key, :final label, :final shows) => FieldRow(
              fieldOf(key),
              v.row(key, shows),
              label: label,
              key: ValueKey('quick $key'),
            ),
            _ => const SizedBox(),
          },
        if (open)
          Container(
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.only(left: 8),
            decoration: const BoxDecoration(
              border: Border(
                left: BorderSide(width: 2, color: Color(0xFF454B57)),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final k in [...t.fields.where(used), if (_all) ...more])
                  FieldRow(fieldOf(k), v.row(k), key: ValueKey(k)),
                if (more.isNotEmpty)
                  TextButton(
                    onPressed: () => _change(() => _all = !_all),
                    child: Text(
                      _all ? 'Fewer Values' : '${more.length} More Values',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _footer(String scene, LookLayers layers) {
    final target = _targetOf(layers);
    final name = _nameOf(target, scene, layers);
    final n = _edits.countOf(target, name);
    void compare(bool on) => _change(() => _edits.hidden = on);
    return Container(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFF2A2D33))),
      ),
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        children: [
          Listener(
            onPointerDown: _edits.isEmpty ? null : (_) => compare(true),
            onPointerUp: (_) => compare(false),
            onPointerCancel: (_) => compare(false),
            child: Tooltip(
              message: 'Hold it to see the frame without your changes.',
              child: TextButton(
                onPressed: _edits.isEmpty ? null : () {},
                child: const Text(
                  'Hold for Before',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ),
          ),
          TextButton(
            onPressed: n == 0
                ? null
                : () => _change(() {
                    _edits
                      ..begin()
                      ..clear(target, name);
                  }),
            child: Text(
              n == 0 ? 'No Changes' : 'Reset All ($n)',
              style: const TextStyle(fontSize: 12),
            ),
          ),
          Tooltip(
            message: 'Copies your changes. They are saved in\n${widget.file}',
            child: TextButton(
              onPressed: _edits.isEmpty
                  ? null
                  : () => Clipboard.setData(ClipboardData(text: _edits.text)),
              child: const Text('Copy', style: TextStyle(fontSize: 12)),
            ),
          ),
        ],
      ),
    );
  }
}

/// The values of the scene or of its mood with the edits of one target.
class _Values implements EditValues {
  _Values(this._state, LookLayers layers, this._target, this._name)
    : _now = layers.values((l) => l.kind.index <= _kindOf(_target).index),
      _shown = (_state._shown ?? layers).values(),
      _base = layers.values(
        (l) => l.kind.index <= _kindOf(_target).index && !_isOf(l, _target),
      );
  final _LookEditorState _state;
  final EditTarget _target;
  final String _name;
  final Map<String, (Object?, LookLayer)> _now, _shown, _base;

  static bool _isOf(LookLayer l, EditTarget target) =>
      l.edited && l.kind == _kindOf(target);

  static LookLayerKind _kindOf(EditTarget target) => switch (target) {
    EditTarget.shot => LookLayerKind.shot,
    EditTarget.scene => LookLayerKind.scene,
    EditTarget.mood => LookLayerKind.mood,
  };

  LookEdits get _edits => _state._edits;

  bool get relit => _now['relight.sun']?.$1 != null;

  @override
  bool get baked => _state._host.displayValues;

  @override
  Object now(String key) => _now[key]?.$1 ?? standardOf(fieldOf(key));

  @override
  Object base(String key) => _base[key]?.$1 ?? standardOf(fieldOf(key));

  @override
  bool edited(String key) => switch (_now[key]) {
    (_, final layer) => _isOf(layer, _target),
    null => false,
  };

  @override
  bool covered(String key) => switch (_shown[key]?.$2.kind) {
    final kind? => kind.index > _kindOf(_target).index,
    null => false,
  };

  @override
  void begin() => _edits.begin();

  @override
  void setAll(Map<String, Object?> values) => _state._change(() {
    for (final MapEntry(:key, :value) in values.entries) {
      if (!covered(key)) _state._set(_target, _name, key, value);
    }
  });

  @override
  void resetAll(Iterable<String> keys) => _state._change(() {
    for (final k in keys) {
      _edits.remove(_target, _name, k);
    }
  });

  /// The row of the single value [key]. A change of it raises the others in
  /// [shows] to these values at least.
  RowEdit row(String key, [Map<String, double> shows = const {}]) => RowEdit(
    value: _now[key]?.$1,
    edited: edited(key),
    covered: covered(key),
    begin: begin,
    set: (v) => setAll({
      key: v,
      for (final MapEntry(key: other, value: least) in shows.entries)
        if (now(other) case final num have when have < least) other: least,
    }),
    reset: () => resetAll([key]),
  );
}
