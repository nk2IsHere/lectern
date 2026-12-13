// The S2 season's UI assets as the slicer converted them, read at run time
// from the season's overlay in the game folder. Textures are
// `textures/<name>.ktx2`, a mod's own art `textures/<name>.png`, and bitmap
// fonts `fonts/<name>.json` with their pages as `textures/<name>_page<i>.ktx2`.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueNotifier;

import 'package:mcsm_look/mcsm_look.dart' show TextFont;
import 'package:mcsm_paths/mcsm_paths.dart';

import 'texture_image.dart';

/// A bitmap font of the game and its page textures.
final class UiFont {
  UiFont(this.name, this.font, this.pages);

  /// The font's file stem, such as `GameplayDisplaySmall`.
  final String name;
  final TextFont font;
  final List<ui.Image> pages;
}

/// The UI textures and fonts of one season overlay. A texture or font that
/// is not there reads as null, and the widgets draw a plain stand-in.
final class UiAssets {
  UiAssets._(
    this.root, [
    this.fallbacks = const [],
    this.fontFallback,
    this.textFamily,
  ]);

  /// A set without files, in which every lookup is null. Its texts draw in
  /// [textFamily], a font of the app, or the system's font without one.
  UiAssets.empty({this.textFamily})
    : root = null,
      fallbacks = const [],
      fontFallback = null;

  /// The season overlay's folder, such as `<data>/converted/game/s2`.
  final String? root;

  /// The overlay folders that [loadImage] reads a texture from when [root]
  /// lacks it, such as S1's for the images in S1's texts.
  final List<String> fallbacks;

  /// Gives the font that [font] reads for a font name that the overlay
  /// lacks, such as S1's Mojang Bitmap for S2's fonts in a look made from S1
  /// alone.
  final String? Function(String name)? fontFallback;

  /// The family of the app's fonts that a text draws in when its font is
  /// not loaded, or null for the system's font.
  final String? textFamily;

  /// The line height of each of S2's fonts in reference pixels, which a
  /// text in [textFamily] takes [LOCAL S2 fonts' Font::mHeight].
  static const fontHeights = {
    'GameplayBodyLarge': 60.0,
    'GameplayBodyMedium': 40.0,
    'GameplayBodySmall': 30.0,
    'GameplayDisplayLarge': 72.0,
    'GameplayDisplayMedium': 48.0,
    'GameplayDisplaySmall': 31.0,
    'MenuBodyLarge': 60.0,
    'MenuBodyMedium': 40.0,
    'MenuBodySmall': 28.0,
    'MenuDisplayLarge': 60.0,
    'MenuDisplayMedium': 40.0,
    'MenuDisplaySmall': 26.0,
  };

  final _images = <String, ui.Image>{};
  final _loading = <String, Future<ui.Image?>>{};
  final _fonts = <String, UiFont>{};
  final _byFont = <TextFont, UiFont>{};

  /// Loads [textures] and every font of the overlay's `fonts/` folder.
  static Future<UiAssets> load(
    String root, {
    Iterable<String> textures = const [],
    List<String> fallbacks = const [],
    String? Function(String name)? fontFallback,
    String? textFamily,
  }) async {
    final a = UiAssets._(root, fallbacks, fontFallback, textFamily);
    await Future.wait([for (final t in textures) a.loadImage(t)]);
    for (final e in overlayEntries(root, 'fonts')) {
      final name = e.file?.baseName;
      if (name == null || !name.endsWith('.json')) continue;
      await a._loadFont(name.substring(0, name.length - 5));
    }
    return a;
  }

  /// The texture [name] (its stem, `.d3dtx`, `.ktx2` or `.png` allowed) when
  /// loaded, or the picture that [swap] gives in its place.
  ui.Image? image(String name) {
    final stem = _stem(name);
    final i = _images[stem];
    if (i == null) return null;
    return swap?.call(stem, i) ?? i;
  }

  /// Gives a picture in place of the loaded texture of a stem, or null to
  /// keep it. The UI mod gives its pictures of the buttons that the player
  /// bound, in the pad style in use.
  static ui.Image? Function(String stem, ui.Image image)? swap;

  /// Counts the changes of the pictures that [swap] gives. The texts lay
  /// their pictures out again on each.
  static final swapped = ValueNotifier(0);

  /// The agents of 3D scenes that the screens of play draw in the
  /// renderer's place, by name: the in-world prompts in the look of the
  /// input that the player bound. The player hides them from the renderer.
  static final worldDrawn = ValueNotifier<Set<String>>(const {});

  /// The texture [name], loaded on first use. Completes with null when the
  /// overlay lacks it.
  Future<ui.Image?> loadImage(String name) {
    final stem = _stem(name);
    if (_images[stem] case final i?) return Future.value(i);
    final dir = root;
    if (dir == null) return Future.value();
    if (_loading[stem] case final f?) return f;
    _reads.start();
    return _loading[stem] =
        _decodeFirst([
          ?overlayTextureFile(dir, stem),
          for (final f in fallbacks) ?overlayTextureFile(f, stem),
        ]).then((i) {
          if (i != null) _images[stem] = i;
          _reads.end();
          return i;
        });
  }

  /// The texture reads of [loadImage] that have not ended.
  ReadCount get reads => _reads;
  final _reads = ReadCount();

  static Future<ui.Image?> _decodeFirst(List<GameFile> files) async {
    for (final f in files) {
      if (await decodeTextureImage(f) case final i?) return i;
    }
    return null;
  }

  /// The font [name] (its stem, `.font` allowed).
  UiFont? font(String name) {
    final stem = _stem(name);
    if (_fonts[stem] case final f?) return f;
    final other = fontFallback?.call(stem);
    return other == null ? null : _fonts[other];
  }

  /// The font that holds [f], for a text laid out with a `^font:…^` tag.
  UiFont? fontOf(TextFont f) => _byFont[f];

  Future<void> _loadFont(String name) async {
    final dir = root!;
    try {
      final file = overlayGameFile(dir, 'fonts/$name.json');
      if (file == null) return;
      final json = jsonDecode(file.readAsString()) as Map<String, Object?>;
      final pages = <ui.Image>[];
      for (var p = 0; p < ((json['pages'] as num?)?.toInt() ?? 1); p++) {
        final file = overlayGameFile(dir, texturePath('${name}_page$p'));
        final page = file == null ? null : await decodeTextureImage(file);
        if (page == null) return;
        pages.add(page);
      }
      final f = UiFont(name, TextFont.fromJson(json), pages);
      _fonts[name] = f;
      _byFont[f.font] = f;
    } on FormatException {
      return;
    } on FileSystemException {
      return;
    }
  }

  static String _stem(String name) {
    var s = name;
    for (final ext in const ['.d3dtx', '.ktx2', '.png', '.font', '.json']) {
      if (s.toLowerCase().endsWith(ext)) {
        s = s.substring(0, s.length - ext.length);
      }
    }
    return s;
  }
}

/// Counts reads in flight, for a caller that waits until none is left.
final class ReadCount {
  int _open = 0;
  Completer<void>? _none;

  /// Whether a read has not ended.
  bool get reading => _open > 0;

  void start() => _open++;

  void end() {
    if (--_open > 0) return;
    _none?.complete();
    _none = null;
  }

  /// Completes when no read is in flight.
  Future<void> idle() =>
      _open == 0 ? Future.value() : (_none ??= Completer<void>()).future;
}
