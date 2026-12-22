// Makes a texture pack from the game's own textures for the checks of the
// player's texture packs. Its pictures belong to the game. Keep the pack in
// a scratch folder and never commit or share it.
//
//   dart run tool/texture_pack.dart <episode> <mod folder> --texture=<stem>[,…]
//   dart run tool/texture_pack.dart <episode> <mod folder> --scene=<set>
//
// --texture tints the named textures in magenta, so every draw of them shows
// in a capture. --scene doubles the sides of every texture in the cooked
// arrays of a scene, such as `adv_beacontown`. Without a match it lists the
// episode's scenes. `mcsm mods prepare <mod folder>` comes next.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:args/args.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/mods/original_texture.dart';
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

void main(List<String> args) {
  final a =
      (ArgParser()
            ..addOption('game', defaultsTo: gameDir())
            ..addMultiOption('texture')
            ..addOption('scene'))
          .parse(args);
  final [episode, folder] = a.rest;
  final slice = '${slashed(a['game'] as String)}/$episode';
  final tint = a['texture'] as List<String>;
  final stems = tint.isNotEmpty ? tint : _sceneTextures(slice, a['scene']);
  File('$folder/metadata.yml')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(
      'title: Check of ${stems.length} textures\n'
      'version: "1"\napi: 1\ndependencies: [$episode]\n',
    );
  Directory('$folder/textures').createSync();
  var made = 0, left = 0;
  for (final stem in stems) {
    final f = sliceGameFile(slice, texturePath(stem));
    if (f == null || OriginalTexture.read(stem, f).refusal != null) {
      stderr.writeln('left out: $stem');
      left++;
      continue;
    }
    final t = ktx2Rgba8(f.bytes());
    final (:width, :height, :rgba) = tint.isNotEmpty ? _tinted(t) : _doubled(t);
    File(
      '$folder/textures/$stem.png',
    ).writeAsBytesSync(encodePng(width, height, rgba, level: 1));
    made++;
  }
  stdout.writeln('$folder: $made textures, $left left out');
}

typedef _Picture = ({int width, int height, Uint8List rgba});

/// The textures in the cooked arrays of the scenes whose name holds [name].
List<String> _sceneTextures(String slice, Object? name) {
  final cooked =
      slicePulledSource(slice) ?? (throw StateError('$slice is not cooked'));
  final scenes = [
    for (final s in cooked.folders(''))
      if (cooked.exists('$s/cooked.json')) s,
  ]..sort();
  final found = scenes
      .where((s) => name != null && s.contains('$name'))
      .toList();
  if (found.isEmpty) {
    stdout.writeln('The scenes of the episode:\n${scenes.join('\n')}');
    exit(1);
  }
  return {
    for (final s in found)
      for (final array in CookedScene.fromJson(
        jsonDecode(utf8.decode(cooked.read('$s/cooked.json')))
            as Map<String, Object?>,
      ).arrays)
        ...array.layers,
  }.toList()..sort();
}

_Picture _tinted(_Picture t) {
  final out = Uint8List.fromList(t.rgba);
  for (var i = 0; i < out.length; i += 4) {
    out[i] = 128 + out[i] ~/ 2;
    out[i + 1] = out[i + 1] ~/ 4;
    out[i + 2] = 128 + out[i + 2] ~/ 2;
  }
  return (width: t.width, height: t.height, rgba: out);
}

/// [t] with each pixel as a block of four.
_Picture _doubled(_Picture t) {
  final from = Uint32List.sublistView(t.rgba);
  final out = Uint32List(from.length * 4);
  final w = t.width;
  for (var y = 0; y < t.height * 2; y++) {
    for (var x = 0; x < w * 2; x++) {
      out[y * w * 2 + x] = from[(y >> 1) * w + (x >> 1)];
    }
  }
  return (width: w * 2, height: t.height * 2, rgba: Uint8List.sublistView(out));
}
