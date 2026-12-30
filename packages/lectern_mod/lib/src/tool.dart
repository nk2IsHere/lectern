/// The start of a shot: the camera's name, its place and the direction in which
/// it looks, `x y z` each in the game's world.
typedef ToolShot = ({String camera, List<double> at, List<double> toward});

/// What the running game shows, for a tool beside it.
final class ToolView {
  const ToolView({
    this.scene,
    this.shot,
    this.entry,
    this.displayValues = false,
  });

  /// The 3D scene on the screen without its `.scene`, or null.
  final String? scene;

  /// The shot on the screen, or null before the first one.
  final ToolShot? shot;

  /// The entry that the mod's part `Look` gave for the frame, or null.
  final String? entry;

  /// Whether the scenes of this game hold display values and baked light.
  final bool displayValues;

  Map<String, Object?> toJson() => {
    'scene': scene,
    'shot': shot == null ? null : [shot!.camera, shot!.at, shot!.toward],
    'entry': entry,
    'displayValues': displayValues,
  };

  static ToolView fromJson(Map<String, Object?> j) => ToolView(
    scene: j['scene'] as String?,
    shot: switch (j['shot']) {
      [final String camera, final List at, final List toward] => (
        camera: camera,
        at: _numbers(at),
        toward: _numbers(toward),
      ),
      _ => null,
    },
    entry: j['entry'] as String?,
    displayValues: j['displayValues']! as bool,
  );
}

List<double> _numbers(Object? list) => [
  for (final v in list! as List) (v as num).toDouble(),
];

/// A tool as Lectern shows it: a title with buttons, the fields under each other
/// and buttons at the end. Lectern adds the ones that hold the game, go through
/// it and close the tool.
final class ToolPanel {
  const ToolPanel(
    this.title, {
    this.note = '',
    this.buttons = const [],
    this.fields = const [],
    this.footer = const [],
  });

  final String title;

  /// The line under the title.
  final String note;
  final List<ToolButton> buttons, footer;
  final List<ToolField> fields;

  /// The parts that can have an input, whose ids are all different.
  Iterable<ToolPart> get parts => [...buttons, ...fields, ...footer];

  Map<String, Object?> toJson() => {
    'title': title,
    'note': note,
    'buttons': [for (final b in buttons) b.toJson()],
    'fields': [for (final f in fields) f.toJson()],
    'footer': [for (final b in footer) b.toJson()],
  };

  /// The panel that [toJson] wrote, whose inputs go to [send].
  static ToolPanel fromJson(Map<String, Object?> j, ToolSend send) {
    List<ToolButton> buttons(String of) => [
      for (final b in j[of]! as List)
        ToolButton._of((b as Map).cast<String, Object?>(), send),
    ];
    return ToolPanel(
      j['title']! as String,
      note: j['note']! as String,
      buttons: buttons('buttons'),
      fields: [
        for (final f in j['fields']! as List)
          ToolField.fromJson((f as Map).cast(), send),
      ],
      footer: buttons('footer'),
    );
  }
}

/// Takes the input [action] with its [value] of the part [id].
typedef ToolSend = void Function(String id, String action, Object? value);

/// A part of a panel with an id.
abstract interface class ToolPart {
  String get id;

  /// Carries out an input of the person.
  void take(String action, Object? value);
}

/// The icon of a button in the title of a tool.
enum ToolIcon { shown, hidden, undo }

/// A button of a tool with a text, or with an icon in the title.
final class ToolButton implements ToolPart {
  const ToolButton(
    this.id,
    this.label, {
    this.help = '',
    this.icon,
    this.lit = false,
    this.onPressed,
    this.onHeld,
  });

  @override
  final String id;
  final String label, help;
  final ToolIcon? icon;

  /// Whether the button shows that something is on.
  final bool lit;

  /// A button without [onPressed] and without [onHeld] is grey.
  final void Function()? onPressed;

  /// Called with true as the button goes down and with false as it goes up.
  final void Function(bool down)? onHeld;

  @override
  void take(String action, Object? value) => switch (action) {
    'hold' => onHeld?.call(value! as bool),
    _ => onPressed?.call(),
  };

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    'help': help,
    'icon': icon?.name,
    'lit': lit,
    'press': onPressed != null,
    'hold': onHeld != null,
  };

  static ToolButton _of(Map<String, Object?> j, ToolSend send) {
    final id = j['id']! as String;
    return ToolButton(
      id,
      j['label']! as String,
      help: j['help']! as String,
      icon: switch (j['icon']) {
        final String name => ToolIcon.values.byName(name),
        _ => null,
      },
      lit: j['lit']! as bool,
      onPressed: j['press'] == true ? () => send(id, 'press', null) : null,
      onHeld: j['hold'] == true ? (down) => send(id, 'hold', down) : null,
    );
  }
}

/// A field of a tool.
sealed class ToolField implements ToolPart {
  const ToolField(this.id, {this.inset = false});

  /// The id, which no other part of the panel has. A field keeps what Lectern
  /// itself remembers of it, such as an open colour, while its id is there.
  @override
  final String id;

  /// Whether the field belongs to the [ToolHeading] above it.
  final bool inset;

  @override
  void take(String action, Object? value) {}

  Map<String, Object?> get _more;
  Map<String, Object?> toJson() => {
    'kind': _kinds[runtimeType],
    'id': id,
    if (inset) 'inset': true,
    ..._more,
  };

  static const _kinds = {
    ToolSlider: 'slider',
    ToolColour: 'colour',
    ToolSwitch: 'switch',
    ToolChoice: 'choice',
    ToolClock: 'clock',
    ToolPad: 'pad',
    ToolText: 'text',
    ToolChips: 'chips',
    ToolSegments: 'segments',
    ToolHeading: 'heading',
    ToolAction: 'action',
  };

  /// The field that [toJson] wrote, whose inputs go to [send].
  static ToolField fromJson(Map<String, Object?> j, ToolSend send) {
    final id = j['id']! as String, inset = j['inset'] == true;
    String text(String of) => j[of]! as String;
    double number(String of) => (j[of]! as num).toDouble();
    List<String> words(String of) => (j[of]! as List).cast();
    void set(Object? value) => send(id, 'set', value);
    final kind = j['kind'];
    final v = !j.containsKey('label')
        ? null
        : ToolValue(
            text('label'),
            help: text('help'),
            edited: j['edited']! as bool,
            locked: j['locked'] as String?,
            onBegin: () => send(id, 'begin', null),
            onReset: () => send(id, 'reset', null),
          );
    return switch (kind) {
      'slider' => ToolSlider(
        id,
        v!,
        inset: inset,
        value: number('value'),
        text: text('text'),
        onChanged: set,
      ),
      'colour' => ToolColour(
        id,
        v!,
        inset: inset,
        colour: _numbers(j['colour']),
        most: number('most'),
        onChanged: set,
      ),
      'switch' => ToolSwitch(
        id,
        v!,
        inset: inset,
        on: j['on']! as bool,
        onChanged: set,
      ),
      'choice' => ToolChoice(
        id,
        v!,
        inset: inset,
        values: words('values'),
        index: j['index']! as int,
        onChanged: set,
      ),
      'clock' => ToolClock(
        id,
        v!,
        inset: inset,
        hour: number('hour'),
        onChanged: set,
      ),
      'pad' => ToolPad(
        id,
        v!,
        inset: inset,
        height: number('height'),
        turn: number('turn'),
        text: text('text'),
        sun: _numbers(j['sun']),
        above: _numbers(j['above']),
        horizon: _numbers(j['horizon']),
        onChanged: (height, turn) => set([height, turn]),
      ),
      'text' => ToolText(
        id,
        text('text'),
        inset: inset,
        warns: j['warns'] == true,
      ),
      'chips' => ToolChips(
        id,
        inset: inset,
        values: words('values'),
        index: j['index'] as int?,
        groups: j['groups'] == true,
        onChosen: set,
      ),
      'segments' => ToolSegments(
        id,
        inset: inset,
        values: [
          for (final s in j['values']! as List)
            (
              label: (s as List)[0] as String,
              help: s[1] as String,
              enabled: s[2] as bool,
            ),
        ],
        index: j['index']! as int,
        onChosen: set,
      ),
      'heading' => ToolHeading(
        id,
        text('title'),
        inset: inset,
        note: text('note'),
        open: j['open']! as bool,
        action: text('action'),
        onPressed: () => set(null),
      ),
      'action' => ToolAction(
        id,
        text('text'),
        inset: inset,
        onPressed: () => set(null),
      ),
      _ => throw FormatException('A field of the kind $kind'),
    };
  }
}

/// The label of a field with a value, and what holds for every kind of value.
final class ToolValue {
  const ToolValue(
    this.label, {
    this.help = '',
    this.edited = false,
    this.locked,
    this.onBegin,
    this.onReset,
  });

  final String label, help;

  /// Whether the person changed the value. The field then has a button that
  /// takes the change back.
  final bool edited;

  /// The reason that the value cannot change here, or null.
  final String? locked;

  /// Called before the first change of a drag.
  final void Function()? onBegin;
  final void Function()? onReset;

  bool _take(String action) {
    switch (action) {
      case 'begin':
        onBegin?.call();
      case 'reset':
        onReset?.call();
      default:
        return false;
    }
    return true;
  }

  Map<String, Object?> _json(Map<String, Object?> more) => {
    'label': label,
    'help': help,
    'edited': edited,
    'locked': locked,
    ...more,
  };
}

/// A slider from 0 to 1 with [text] beside it.
final class ToolSlider extends ToolField {
  const ToolSlider(
    super.id,
    this.about, {
    super.inset,
    required this.value,
    required this.text,
    required this.onChanged,
  });
  final ToolValue about;
  final double value;
  final String text;
  final void Function(double value) onChanged;

  @override
  void take(String action, Object? value) {
    if (!about._take(action)) onChanged((value! as num).toDouble());
  }

  @override
  Map<String, Object?> get _more => about._json({'value': value, 'text': text});
}

/// A colour in linear light whose brightness goes up to [most]. Lectern shows it
/// as a swatch that opens sliders for hue, strength and brightness.
final class ToolColour extends ToolField {
  const ToolColour(
    super.id,
    this.about, {
    super.inset,
    required this.colour,
    this.most = 1,
    required this.onChanged,
  });
  final ToolValue about;
  final List<double> colour;
  final double most;
  final void Function(List<double> colour) onChanged;

  @override
  void take(String action, Object? value) {
    if (!about._take(action)) onChanged(_numbers(value));
  }

  @override
  Map<String, Object?> get _more =>
      about._json({'colour': colour, 'most': most});
}

/// A value that is on or off.
final class ToolSwitch extends ToolField {
  const ToolSwitch(
    super.id,
    this.about, {
    super.inset,
    required this.on,
    required this.onChanged,
  });
  final ToolValue about;
  final bool on;
  final void Function(bool on) onChanged;

  @override
  void take(String action, Object? value) {
    if (!about._take(action)) onChanged(value! as bool);
  }

  @override
  Map<String, Object?> get _more => about._json({'on': on});
}

/// One of [values], the one at [index].
final class ToolChoice extends ToolField {
  const ToolChoice(
    super.id,
    this.about, {
    super.inset,
    required this.values,
    required this.index,
    required this.onChanged,
  });
  final ToolValue about;
  final List<String> values;
  final int index;
  final void Function(int index) onChanged;

  @override
  void take(String action, Object? value) {
    if (!about._take(action)) onChanged(value! as int);
  }

  @override
  Map<String, Object?> get _more =>
      about._json({'values': values, 'index': index});
}

/// An hour of the day, from 0 up to 24, over a strip with the colours of the
/// sky.
final class ToolClock extends ToolField {
  const ToolClock(
    super.id,
    this.about, {
    super.inset,
    required this.hour,
    required this.onChanged,
  });
  final ToolValue about;
  final double hour;
  final void Function(double hour) onChanged;

  @override
  void take(String action, Object? value) {
    if (!about._take(action)) onChanged((value! as num).toDouble());
  }

  @override
  Map<String, Object?> get _more => about._json({'hour': hour});
}

/// A place in the sky by its height over the horizon, 0 to 90 degrees, and its
/// turn, -180 to 180. It shows as a sun on a pad with the linear colours of the
/// sky.
final class ToolPad extends ToolField {
  const ToolPad(
    super.id,
    this.about, {
    super.inset,
    required this.height,
    required this.turn,
    required this.text,
    required this.sun,
    required this.above,
    required this.horizon,
    required this.onChanged,
  });
  final ToolValue about;
  final double height, turn;

  /// The line under the pad.
  final String text;
  final List<double> sun, above, horizon;
  final void Function(double height, double turn) onChanged;

  @override
  void take(String action, Object? value) {
    if (about._take(action)) return;
    final [height, turn] = _numbers(value);
    onChanged(height, turn);
  }

  @override
  Map<String, Object?> get _more => about._json({
    'height': height,
    'turn': turn,
    'text': text,
    'sun': sun,
    'above': above,
    'horizon': horizon,
  });
}

/// A line of text, in the colour of a warning when it [warns].
final class ToolText extends ToolField {
  const ToolText(super.id, this.text, {super.inset, this.warns = false});
  final String text;
  final bool warns;

  @override
  Map<String, Object?> get _more => {'text': text, 'warns': warns};
}

/// Small buttons in a few lines, of which the one at [index] is on. With [groups]
/// they look like tabs over the next field.
final class ToolChips extends ToolField {
  const ToolChips(
    super.id, {
    super.inset,
    required this.values,
    this.index,
    this.groups = false,
    required this.onChosen,
  });
  final List<String> values;
  final int? index;
  final bool groups;
  final void Function(int index) onChosen;

  @override
  void take(String action, Object? value) => onChosen(value! as int);

  @override
  Map<String, Object?> get _more => {
    'values': values,
    'index': index,
    'groups': groups,
  };
}

/// A button of [ToolSegments].
typedef ToolSegment = ({String label, String help, bool enabled});

/// A row of joined buttons, of which the one at [index] is on.
final class ToolSegments extends ToolField {
  const ToolSegments(
    super.id, {
    super.inset,
    required this.values,
    required this.index,
    required this.onChosen,
  });
  final List<ToolSegment> values;
  final int index;
  final void Function(int index) onChosen;

  @override
  void take(String action, Object? value) => onChosen(value! as int);

  @override
  Map<String, Object?> get _more => {
    'values': [
      for (final v in values) [v.label, v.help, v.enabled],
    ],
    'index': index,
  };
}

/// The title of the fields under it, which opens and closes those that are
/// [ToolField.inset]. The mod leaves these out while it is closed.
final class ToolHeading extends ToolField {
  const ToolHeading(
    super.id,
    this.title, {
    super.inset,
    this.note = '',
    required this.open,
    required this.action,
    required this.onPressed,
  });

  /// The [note] is a short text beside [action], the word for the next press.
  final String title, note, action;
  final bool open;
  final void Function() onPressed;

  @override
  void take(String action, Object? value) => onPressed();

  @override
  Map<String, Object?> get _more => {
    'title': title,
    'note': note,
    'open': open,
    'action': action,
  };
}

/// A button on a line of its own.
final class ToolAction extends ToolField {
  const ToolAction(super.id, this.text, {super.inset, required this.onPressed});
  final String text;
  final void Function() onPressed;

  @override
  void take(String action, Object? value) => onPressed();

  @override
  Map<String, Object?> get _more => {'text': text};
}
