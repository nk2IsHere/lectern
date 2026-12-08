// The main menu's look of a season, which `menu.yml` in the season's folder
// of the UI mod gives and a mod over the UI mod changes field by field.
import 'dart:io';

import 'package:yaml/yaml.dart';

/// The pictures of a season's episode cards and backdrops.
enum UiMenuCards {
  /// Our own episode art in the UI mod, else the look's [UiMenuLook.card]
  /// and [UiMenuLook.backdrop].
  made,

  /// The season's own display art of each episode.
  display,
}

/// The main menu's look of one season.
final class UiMenuLook {
  const UiMenuLook({
    this.colour,
    this.font,
    this.fontSmall,
    this.fontLarge,
    this.cards = UiMenuCards.made,
    this.card = '',
    this.backdrop = '',
    this.still = '',
    this.music,
    this.sounds,
    this.sceneBackdrop = false,
    this.ownKit = false,
    this.kit = false,
    this.description = '',
  });

  /// The file in a mod's folder of a season.
  static const file = 'menu.yml';

  /// The colour of the headings of the episodes' panel titles, such as
  /// `#f2a33a`, or null for the markup's own.
  final String? colour;

  /// The fonts that stand in for the kit's middle, small and large fonts,
  /// or null for the kit's own.
  final String? font, fontSmall, fontLarge;
  final UiMenuCards cards;

  /// The card and the backdrop of an episode without art of its own.
  final String card, backdrop;

  /// The main page's picture until its live backdrop draws.
  final String still;

  /// The event of the main menu's music, or null for none.
  final String? music;

  /// The event of each UI sound, `{file}` standing for the sound's file, or
  /// null for the kit's own events.
  final String? sounds;

  /// The look shows its season's menu scene behind every page and the scene
  /// plays the music.
  final bool sceneBackdrop;

  /// The look draws the kit with the UI mod's own textures of `made/` ahead
  /// of the seasons'.
  final bool ownKit;

  /// The season whose look and menu files the menu and the setup take
  /// first.
  final bool kit;

  /// The look in one sentence, for the row of Settings that picks it.
  final String description;

  /// The fonts that the look draws in, large first.
  List<String> get fonts => [?fontLarge, ?font, ?fontSmall];

  /// The font that stands in for the kit's font [name] by its size, or null
  /// for a look without fonts of its own.
  String? fontFor(String name) => font == null
      ? null
      : name.contains('Small')
      ? fontSmall ?? font
      : name.contains('Large')
      ? fontLarge ?? font
      : font;

  static const _texts = {
    'colour',
    'font',
    'font_small',
    'font_large',
    'cards',
    'card',
    'backdrop',
    'still',
    'music',
    'sounds',
    'description',
  };
  static const _flags = {'scene_backdrop', 'own_kit', 'kit'};

  // alloc-cold: once per player start.
  /// Reads the look of the season [season] from `<dir>/<season>/menu.yml`
  /// of each folder of [dirs], a later file setting the fields it gives.
  /// Throws a [FormatException] that gives the file and the field for an
  /// unknown field or a value of the wrong form.
  static UiMenuLook read(List<String> dirs, String season) {
    final fields = <String, Object>{};
    for (final d in dirs) {
      final f = File('$d/$season/$file');
      if (!f.existsSync()) continue;
      final y = loadYaml(f.readAsStringSync());
      if (y == null) continue;
      if (y is! YamlMap) {
        throw FormatException('${f.path}: holds no fields.');
      }
      for (final MapEntry(:key, :value) in y.entries) {
        final k = '$key';
        final ok = _texts.contains(k)
            ? value is String
            : _flags.contains(k)
            ? value is bool
            : throw FormatException('${f.path}: $k is not a field of a look.');
        if (!ok) {
          throw FormatException(
            '${f.path}: $k takes ${_texts.contains(k) ? 'a text' : 'true or false'}.',
          );
        }
        if (k == 'cards' && !const ['made', 'display'].contains(value)) {
          throw FormatException('${f.path}: cards takes made or display.');
        }
        fields[k] = value as Object;
      }
    }
    String? text(String k) => fields[k] as String?;
    bool flag(String k) => fields[k] as bool? ?? false;
    return UiMenuLook(
      colour: text('colour'),
      font: text('font'),
      fontSmall: text('font_small'),
      fontLarge: text('font_large'),
      cards: UiMenuCards.values.byName(text('cards') ?? 'made'),
      card: text('card') ?? '',
      backdrop: text('backdrop') ?? '',
      still: text('still') ?? '',
      music: text('music'),
      sounds: text('sounds'),
      sceneBackdrop: flag('scene_backdrop'),
      ownKit: flag('own_kit'),
      kit: flag('kit'),
      description: text('description') ?? '',
    );
  }
}
