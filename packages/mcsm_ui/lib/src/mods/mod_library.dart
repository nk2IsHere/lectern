// The two widget libraries of the screens of mods: rfw's layout widgets and
// the game's look. Their names and arguments are in mcsm_mod_screens, which
// checks a screen's text with them.
import 'package:flutter/widgets.dart';
import 'package:mcsm_mod_screens/mcsm_mod_screens.dart';

import 'package:rfw/rfw.dart';

import '../settings/settings_controls.dart';
import '../settings/settings_hints.dart';
import '../settings/settings_screen.dart' show UiSettingsLayout;
import '../theme/ui_skin.dart';
import '../theme/ui_text.dart';
import '../widgets/list_items.dart';
import 'mod_bright_mask.dart';
import 'mod_controls.dart';
import 'mod_core_widgets.dart';
import 'mod_list.dart';
import 'mod_pan_zoom.dart';
import 'mod_picture.dart';
import 'mod_place.dart';
import 'mod_pointer.dart';
import 'mod_scope.dart';
import 'mod_screen_data.dart' show modText;
import 'mod_slider.dart';

/// The library `core`, rfw's layout widgets of [coreWidgets].
final LocalWidgetLibrary coreWidgetLibrary = () {
  const scrolls = {'ListView', 'GridView', 'SingleChildScrollView'};
  return LocalWidgetLibrary({
    for (final name in coreWidgets.keys)
      name: (context, source) {
        final make = modCoreWidgets[name]!;
        if (!scrolls.contains(name)) return make(context, _Source(source));
        final s = _ListSource(source);
        return _list(s, make(context, s));
      },
  });
}();

Widget _list(_Source s, Widget child) => ModList(
  axis:
      ArgumentDecoders.enumValue<Axis>(Axis.values, s, ['scrollDirection']) ??
      Axis.vertical,
  show: s.v<int>(['show']),
  stops: [
    for (var i = 0; i < s.length(['stops']); i++) ?s.v<int>(['stops', i]),
  ],
  fade: s.number('fade') ?? 0,
  child: child,
);

/// The library `lectern`, the widgets of [lecternWidgets].
final LocalWidgetLibrary lecternWidgetLibrary = LocalWidgetLibrary({
  for (final MapEntry(:key, :value) in _lectern.entries)
    key: (context, source) => value(context, _Source(source)),
});

const _lectern = <String, Widget Function(BuildContext, _Source)>{
  'Text': _text,
  'Button': _button,
  'Panel': _panel,
  'ListRow': _listRow,
  'Slider': _slider,
  'Legend': _legend,
  'Picture': _picture,
  'PanZoom': _panZoom,
  'Zoomed': _zoomed,
  'Line': _line,
  'Place': _place,
  'Input': _input,
  'SettingSlider': _settingSlider,
  'StoneButton': _stoneButton,
  'BrightMask': _brightMask,
};

/// A widget's arguments with whole numbers and decimals alike. The UI model
/// holds every number as a double, and a screen's text may give a length
/// without a decimal point.
class _Source implements DataSource {
  _Source(this.s);

  final DataSource s;

  @override
  T? v<T extends Object>(List<Object> argsKey) {
    final own = s.v<T>(argsKey);
    if (own != null) return own;
    if (T == double) return s.v<int>(argsKey)?.toDouble() as T?;
    if (T == int) return _finite(s.v<double>(argsKey))?.round() as T?;
    return null;
  }

  static double? _finite(double? d) => d != null && d.isFinite ? d : null;

  double? number(String key) => v<double>([key]);

  bool? flag(String key) => s.v<bool>([key]);

  /// The colour of [key], a number 0xAARRGGBB or a text `#rrggbb` or
  /// `#aarrggbb`. The game's Lua keeps too few digits for the number.
  Color? color(String key) {
    if (v<int>([key]) case final c?) return Color(c & 0xFFFFFFFF);
    final text = s.v<String>([key]);
    if (text == null || !_hex.hasMatch(text)) return null;
    final c = int.parse(text.substring(1), radix: 16);
    return Color(text.length == 7 ? 0xFF000000 | c : c);
  }

  static final _hex = RegExp(r'^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$');

  /// The text of [key], a list's parts joined. A number is written out.
  String text(String key) {
    if (!s.isList([key])) return _scalar([key]);
    final out = StringBuffer();
    for (var i = 0; i < s.length([key]); i++) {
      out.write(_scalar([key, i]));
    }
    return '$out';
  }

  String _scalar(List<Object> key) => modText(
    s.v<String>(key) ?? s.v<double>(key) ?? s.v<int>(key) ?? s.v<bool>(key),
  );

  @override
  bool isList(List<Object> argsKey) => s.isList(argsKey);
  @override
  int length(List<Object> argsKey) => s.length(argsKey);
  @override
  bool isMap(List<Object> argsKey) => s.isMap(argsKey);
  @override
  Widget child(List<Object> argsKey) => s.child(argsKey);
  @override
  Widget? optionalChild(List<Object> argsKey) => s.optionalChild(argsKey);
  @override
  List<Widget> childList(List<Object> argsKey) => s.childList(argsKey);
  @override
  Widget builder(List<Object> argsKey, DynamicMap builderArg) =>
      s.builder(argsKey, builderArg);
  @override
  Widget? optionalBuilder(List<Object> argsKey, DynamicMap builderArg) =>
      s.optionalBuilder(argsKey, builderArg);
  @override
  VoidCallback? voidHandler(
    List<Object> argsKey, [
    DynamicMap? extraArguments,
  ]) => s.voidHandler(argsKey, extraArguments);
  @override
  T? handler<T extends Function>(
    List<Object> argsKey,
    HandlerGenerator<T> generator,
  ) => s.handler(argsKey, generator);

  /// The handler of [key] called with a value, which its event carries.
  ValueChanged<double>? valued(String key) => s.handler(
    [key],
    (trigger) =>
        (double value) => trigger({'value': value}),
  );
}

/// The arguments of a list, which takes the controller of its [ModList]
/// whatever the screen says.
class _ListSource extends _Source {
  _ListSource(super.s);

  @override
  T? v<T extends Object>(List<Object> argsKey) =>
      argsKey.length == 1 && argsKey[0] == 'primary'
      ? true as T
      : super.v<T>(argsKey);
}

const _white = Color(0xFFFFFFFF), _grey = Color(0xFFCCCCCC);
const _disabled = Color(0xFF777777);

/// The styles of `Text` by name.
final _styles = {
  'title': UiStyles.title,
  'header': UiStyles.header.copyWith(color: const Color(0xFFFFD866)),
  'label': UiStyles.rowLabel,
  'body': UiStyles.body,
};

/// The ground under a text. On the light window of a [_panel] a text is dark
/// and without a shadow, as in the game's popups. A dark ground inside the
/// window, such as a button, has [window] false.
class _Ground extends InheritedWidget {
  const _Ground({required this.window, required super.child});

  final bool window;

  /// [style] for a text of the ground around [context].
  static UiTextStyle styleOn(BuildContext context, UiTextStyle style) {
    final ground = context.dependOnInheritedWidgetOfExactType<_Ground>();
    if (ground == null || !ground.window) return style;
    return UiTextStyle(
      font: style.font,
      glyphScale: style.glyphScale,
      leading: style.leading,
      color: const Color(0xFF5D5D5D),
    );
  }

  @override
  bool updateShouldNotify(_Ground old) => old.window != window;
}

Widget _text(BuildContext context, _Source s) {
  final style = _Ground.styleOn(
    context,
    _styles[s.text('style')] ?? UiStyles.rowLabel,
  );
  final text = s.text('text');
  final lines = s.v<int>(['maxLines']) ?? 0;
  return UiText(
    text,
    style: style.copyWith(
      color: s.color('color'),
      glyphScale: s.number('scale'),
    ),
    align: switch (s.text('align')) {
      'center' => UiAlign.center,
      'right' => UiAlign.right,
      _ => UiAlign.left,
    },
    width: s.number('width'),
    maxLines: lines,
    // A cut inside the game's markup would show a part of a tag.
    ellipsis: lines > 0 && !text.contains('^') && !text.contains('<'),
  );
}

/// The least room at a button's sides and the height of a line of its
/// label.
const _buttonPad = 20.0, _buttonLine = 32.0;

Widget _button(BuildContext context, _Source s) {
  final width = s.number('width');
  final height = s.number('height') ?? UiMetrics.control;
  final enabled = s.flag('enabled') ?? true;
  final tint = s.color('color');
  final child = s.optionalChild(['child']);
  final label = s.text('label');
  return ModControl(
    enabled: enabled,
    autofocus: s.flag('autofocus') ?? false,
    onPress: s.voidHandler(['onPress']),
    onSelect: s.voidHandler(['onSelect']),
    look: (context, lit, pressed) => UiPressedLook(
      pressed: pressed,
      child: UiFocusFrame(
        on: lit,
        locked: !enabled,
        child: UiStoneBox(
          // The dark stone has other edges and would stand out of a row.
          tint: enabled ? tint : const Color(0xFF555555),
          child: SizedBox(
            width: width,
            height: height,
            child: child != null
                ? _Ground(window: false, child: child)
                : Padding(
                    padding: const EdgeInsets.symmetric(horizontal: _buttonPad),
                    child: Center(
                      widthFactor: width == null ? 1 : null,
                      child: UiLift(
                        child: UiText(
                          label,
                          style: UiStyles.rowLabel.copyWith(
                            glyphScale: 0.85,
                            color: enabled ? _white : _disabled,
                          ),
                          width: width == null
                              ? null
                              : (width - 2 * _buttonPad).clamp(1, width),
                          maxLines: (height / _buttonLine).floor().clamp(1, 99),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    ),
  );
}

Widget _panel(BuildContext context, _Source s) {
  final look = s.text('look');
  final child = _Ground(
    window: look == 'window',
    child: Padding(
      padding:
          ArgumentDecoders.edgeInsets(s, ['padding']) ??
          const EdgeInsets.all(24),
      child: s.optionalChild(['child']),
    ),
  );
  final color = s.color('color');
  return ModPointerArea(
    child: SizedBox(
      width: s.number('width'),
      height: s.number('height'),
      child: switch (look) {
        'window' => UiSliceBox(UiSkin.popupWindow, tint: color, child: child),
        'stone' => UiStoneBox(tint: color, child: child),
        _ => ColoredBox(color: color ?? const Color(0xC0000000), child: child),
      },
    ),
  );
}

Widget _listRow(BuildContext context, _Source s) {
  final width = s.number('width') ?? UiSettingsLayout.listWidth;
  final enabled = s.flag('enabled') ?? true;
  final label = s.text('label'), value = s.text('value');
  final onStep = s.valued('onStep');
  final onPress = s.voidHandler(['onPress']);
  void step(int by) => onStep?.call(by.toDouble());
  return ModControl(
    enabled: enabled,
    autofocus: s.flag('autofocus') ?? false,
    onPress: onPress ?? (onStep == null ? null : () => step(1)),
    onStep: onStep == null ? null : step,
    onSelect: s.voidHandler(['onSelect']),
    look: (context, lit, pressed) => ModRow(
      label: label,
      width: width,
      lit: lit,
      enabled: enabled,
      child: onStep != null
          ? UiCycleBox(value: value, enabled: enabled, onStep: step)
          : UiText(
              value,
              style: UiStyles.rowLabel.copyWith(
                glyphScale: 0.85,
                color: !enabled
                    ? _disabled
                    : lit
                    ? _white
                    : _grey,
              ),
              align: UiAlign.right,
              maxLines: 1,
            ),
    ),
  );
}

Widget _slider(BuildContext context, _Source s) {
  final min = s.number('min') ?? 0;
  final max = s.number('max') ?? 1;
  return ModSlider(
    label: s.text('label'),
    value: s.number('value') ?? min,
    min: min,
    max: max,
    step: s.number('step') ?? (max - min) / 10,
    text: s.text('text'),
    width: s.number('width') ?? UiSettingsLayout.listWidth,
    enabled: s.flag('enabled') ?? true,
    autofocus: s.flag('autofocus') ?? false,
    onChange: s.valued('onChange'),
    onSelect: s.voidHandler(['onSelect']),
  );
}

Widget _legend(BuildContext context, _Source s) => UiHintRow([
  for (var i = 0; i < s.length(['entries']); i++)
    ?uiModHint(
      modText(s.v<String>(['entries', i, 'label'])),
      modText(s.v<String>(['entries', i, 'input'])),
    ),
], style: _Ground.styleOn(context, UiHintRow.labelStyle));

Widget _place(BuildContext context, _Source s) => ModPlace(
  x: s.number('x') ?? 0.5,
  y: s.number('y') ?? 0.5,
  child: s.optionalChild(['child']),
);

Widget _input(BuildContext context, _Source s) => ModInput(
  name: s.text('name'),
  height: (s.number('height') ?? 48).clamp(8, 400),
);

Widget _picture(BuildContext context, _Source s) => ModPicture(
  name: s.text('name'),
  width: s.number('width'),
  height: s.number('height'),
  fit:
      ArgumentDecoders.enumValue<BoxFit>(BoxFit.values, s, ['fit']) ??
      BoxFit.contain,
  color: s.color('color'),
  opacity: (s.number('opacity') ?? 1).clamp(0, 1),
  nearest: s.flag('nearest') ?? false,
);

Widget _panZoom(BuildContext context, _Source s) {
  // A scale of 0 would have no inverse for the pointer.
  final min = (s.number('minScale') ?? 0.25).clamp(0.05, 1.0).toDouble();
  return ModPanZoom(
    width: s.number('width') ?? 1920,
    height: s.number('height') ?? 1080,
    x: s.number('x'),
    y: s.number('y'),
    scale: s.number('scale') ?? 1,
    minScale: min,
    maxScale: (s.number('maxScale') ?? 2).clamp(min, 8.0).toDouble(),
    children: s.childList(['children']),
  );
}

Widget _zoomed(BuildContext context, _Source s) => ModZoomed(
  from: s.number('from') ?? 0,
  to: s.number('to') ?? double.infinity,
  child: s.child(['child']),
);

Widget _settingSlider(BuildContext context, _Source s) => ModSettingSlider(
  value: s.number('value') ?? 0,
  step: (s.number('step') ?? 0.1).clamp(0.001, 1).toDouble(),
  width: s.number('width') ?? UiSettingsLayout.sliderWidth,
  autofocus: s.flag('autofocus') ?? false,
  onChange: s.valued('onChange'),
  onPress: s.voidHandler(['onPress']),
);

Widget _stoneButton(BuildContext context, _Source s) => ModStoneButton(
  label: s.text('label'),
  width: s.number('width'),
  autofocus: s.flag('autofocus') ?? false,
  onPress: s.voidHandler(['onPress']),
);

Widget _brightMask(BuildContext context, _Source s) => ModBrightMask(
  name: s.text('name'),
  region: Rect.fromLTRB(
    s.number('left') ?? 0,
    s.number('top') ?? 0,
    s.number('right') ?? 1,
    s.number('bottom') ?? 1,
  ),
  mask: s.number('mask') ?? 1,
  field: s.number('field') ?? 0,
);

Widget _line(BuildContext context, _Source s) => ModLine(
  x1: s.number('x1') ?? 0,
  y1: s.number('y1') ?? 0,
  x2: s.number('x2') ?? 0,
  y2: s.number('y2') ?? 0,
  width: s.number('width') ?? 4,
  color: s.color('color') ?? _grey,
);
