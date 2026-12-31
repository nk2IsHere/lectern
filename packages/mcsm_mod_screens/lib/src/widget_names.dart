/// The library of a screen's layout widgets, `import core;`.
const coreLibrary = 'core';

/// The library of the game's own look, `import lectern;`.
const lecternLibrary = 'lectern';

/// The widget that the player draws of a screen's file.
const rootWidget = 'root';

const _flex = {
  'mainAxisAlignment',
  'mainAxisSize',
  'crossAxisAlignment',
  'textDirection',
  'verticalDirection',
  'textBaseline',
  'children',
};
const _scroll = {
  'scrollDirection',
  'reverse',
  'padding',
  'primary',
  'clipBehavior',
  'dragStartBehavior',
  'keyboardDismissBehavior',
  'restorationId',
};
const _scrollList = {
  ..._scroll,
  'shrinkWrap',
  'addAutomaticKeepAlives',
  'addRepaintBoundaries',
  'addSemanticIndexes',
  'cacheExtent',
  'semanticChildCount',
  'children',
};

/// The arguments that the player adds to rfw's lists. `SingleChildScrollView`
/// has `fade` alone.
const listArguments = {'fade', 'show', 'stops'};

/// The layout widgets of rfw's core library that a screen may use, each with
/// its arguments.
const coreWidgets = <String, Set<String>>{
  'Align': {
    'duration',
    'curve',
    'alignment',
    'widthFactor',
    'heightFactor',
    'onEnd',
    'child',
  },
  'AspectRatio': {'aspectRatio', 'child'},
  'Center': {'widthFactor', 'heightFactor', 'child'},
  'Column': _flex,
  'Expanded': {'flex', 'child'},
  'FittedBox': {'fit', 'alignment', 'clipBehavior', 'child'},
  'Flexible': {'flex', 'fit', 'child'},
  'FractionallySizedBox': {'alignment', 'widthFactor', 'heightFactor', 'child'},
  'GridView': {..._scrollList, ...listArguments, 'gridDelegate'},
  'IntrinsicHeight': {'child'},
  'IntrinsicWidth': {'width', 'height', 'child'},
  'ListView': {..._scrollList, ...listArguments, 'itemExtent', 'prototypeItem'},
  'Padding': {'duration', 'curve', 'padding', 'onEnd', 'child'},
  'Positioned': {
    'duration',
    'curve',
    'start',
    'top',
    'end',
    'bottom',
    'width',
    'height',
    'onEnd',
    'child',
  },
  'Row': _flex,
  'SingleChildScrollView': {..._scroll, 'fade', 'child'},
  'SizedBox': {'width', 'height', 'child'},
  'SizedBoxExpand': {'child'},
  'SizedBoxShrink': {'child'},
  'Spacer': {'flex'},
  'Stack': {'alignment', 'textDirection', 'fit', 'clipBehavior', 'children'},
  'Wrap': {
    'direction',
    'alignment',
    'spacing',
    'runAlignment',
    'runSpacing',
    'crossAxisAlignment',
    'textDirection',
    'verticalDirection',
    'clipBehavior',
    'children',
  },
};

/// The widgets of the library `lectern`, each with its arguments. Lengths are
/// in reference pixels, 1920 by 1080 over the game's screen.
const lecternWidgets = <String, Set<String>>{
  'Text': {'text', 'style', 'color', 'scale', 'align', 'width', 'maxLines'},
  'Button': {
    'label',
    'child',
    'width',
    'height',
    'color',
    'enabled',
    'autofocus',
    'onPress',
    'onSelect',
  },
  'Panel': {'look', 'color', 'width', 'height', 'padding', 'child'},
  'ListRow': {
    'label',
    'value',
    'width',
    'enabled',
    'autofocus',
    'onPress',
    'onStep',
    'onSelect',
  },
  'Slider': {
    'label',
    'value',
    'min',
    'max',
    'step',
    'text',
    'width',
    'enabled',
    'autofocus',
    'onChange',
    'onSelect',
  },
  'Legend': {'entries'},
  'Picture': {'name', 'width', 'height', 'fit', 'color', 'opacity', 'nearest'},
  'PanZoom': {
    'width',
    'height',
    'x',
    'y',
    'scale',
    'minScale',
    'maxScale',
    'children',
  },
  'Zoomed': {'from', 'to', 'child'},
  'Line': {'x1', 'y1', 'x2', 'y2', 'width', 'color'},
  'Place': {'x', 'y', 'child'},
  'Input': {'name', 'height'},
  'SettingSlider': {
    'value',
    'step',
    'width',
    'autofocus',
    'onChange',
    'onPress',
  },
  'StoneButton': {'label', 'width', 'autofocus', 'onPress'},
  'BrightMask': {'name', 'left', 'top', 'right', 'bottom', 'mask', 'field'},
};

/// The arguments of an event. An item is the first argument of the mod's
/// `PrismUI.OnInput` function and a value its third.
const eventArguments = {'item', 'value'};
