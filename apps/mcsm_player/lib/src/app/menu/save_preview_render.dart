// The previews of saves made before the player took them at the save. Save
// Files asks for the preview of the save its panel shows, and a hidden
// session booted from that save, as Continue boots it, renders it once.
// The store is read-only to that session and it plays no audio.
import 'dart:async';
import 'dart:io';

import 'package:flutter/painting.dart' show FileImage;
import 'package:mcsm_game/mcsm_game.dart' show UserStore, WindowOp;

import '../launch/args.dart';
import '../session/save_preview.dart';
import '../session/session.dart';
import 'game_catalog.dart';
import 'menu_backdrop.dart' show menuMemoryShort;
import 'menu_service.dart' show MenuSave;

/// Renders the previews that Save Files asks for, one at a time, the last
/// asked first. [onPreview] is called after each preview written.
final class SavePreviewRenderer {
  SavePreviewRenderer({
    required this.host,
    required this.log,
    required this.onPreview,
  });

  /// The player's command line, for the render options.
  final PlayerArgs host;
  final void Function(String) log;
  final void Function() onPreview;

  final _queue = <({CatalogEntry entry, String store, MenuSave save})>[];

  /// The previews tried in this run. A save whose render showed only dark
  /// frames or failed keeps the episode's art.
  final _tried = <String>{};
  var _running = false;
  var _closed = false;

  /// The memory a hidden session of an episode takes, as the backdrop's.
  static const _needMb = 2560;

  /// The window of the hidden session, twice the preview's size.
  static const _width = previewWidth * 2, _height = previewHeight * 2;

  /// The game's step. A render that picks no picture in [_longest] seconds
  /// of game time stops.
  static const _dt = 1 / 30;
  static const _longest = 30.0;

  /// Asks for the preview of [save] of the store [store], an episode of
  /// [entry]. Nothing happens when it is fresh, tried or rendering.
  void want(CatalogEntry entry, String store, MenuSave save) {
    final path = UserStore.previewPath(store, save.bundle);
    if (_closed || _tried.contains(path)) return;
    _queue.removeWhere((j) => j.save.bundle == save.bundle && j.store == store);
    _queue.add((entry: entry, store: store, save: save));
    if (_running) return;
    // The renders start after the build of the panel that asks.
    _running = true;
    unawaited(Future(_pump));
  }

  /// Stops rendering, the render going on included, and forgets the asks.
  Future<void> close() async {
    _closed = true;
    _queue.clear();
    while (_running) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// Takes asks again after [close].
  void reopen() => _closed = false;

  Future<void> _pump() async {
    try {
      while (_queue.isNotEmpty && !_closed) {
        final job = _queue.removeLast();
        final path = UserStore.previewPath(job.store, job.save.bundle);
        if (previewFresh(job.store, job.save.bundle)) continue;
        if (menuMemoryShort(_needMb) case final why?) {
          log('save preview: ${job.save.bundle} not rendered ($why)');
          _queue.clear();
          break;
        }
        _tried.add(path);
        final sw = Stopwatch()..start();
        try {
          final done = await _render(job.entry, job.store, job.save, path);
          log(
            'save preview: ${job.save.bundle} of ${job.entry.name} '
            '${done ? 'rendered into $path' : 'not rendered, only dark frames'}'
            ' in ${sw.elapsedMilliseconds} ms',
          );
          if (done) {
            await FileImage(File(path)).evict();
            onPreview();
          }
        } on Object catch (e) {
          log('save preview: ${job.save.bundle} not rendered ($e)');
        }
      }
    } finally {
      _running = false;
    }
  }

  /// Boots [entry] from [save] in a hidden session, plays it until
  /// [PreviewPick] picks a picture and writes that to [path]. Returns false
  /// when no picture was picked.
  Future<bool> _render(
    CatalogEntry entry,
    String store,
    MenuSave save,
    String path,
  ) async {
    final args = PlayerArgs.parse([
      '--slice=${entry.path}',
      '--audio=off',
      '--saves=off',
      '--snapshots=off',
      '--pad=off',
      '--panel=off',
      for (final MapEntry(:key, :value) in host.renderPrefs.entries)
        '--render-pref=$key=$value',
    ]);
    final s = await Session.open(
      args,
      log: (m) => log('save preview: $m'),
      noRoute: true,
      // A start with a store reads that store and does not write it.
      start: {
        'kind': 'continue',
        'save': save.bundle,
        'slot': save.slot,
        'store': store,
      },
    );
    try {
      s.sim.post(WindowOp(_width, _height));
      s.renderer?.fitWindow(_width, _height);
      final pick = PreviewPick();
      var played = 0.0, next = 0.0;
      while (!_closed && !s.finished && played < _longest) {
        await s.renderer?.settle();
        await s.step(_dt);
        s.apply();
        played += _dt;
        // One step a display frame at most, which leaves the menu its own.
        await Future<void>.delayed(const Duration(milliseconds: 8));
        if (!s.presenting || played < next) continue;
        next = played + 0.5;
        final shot = await s.renderer!.finish(_dt);
        if (shot == null) continue;
        final image = previewImage(shot, gameScreenOf(s, shot));
        shot.dispose();
        try {
          final luma = await previewLuma(image) ?? 0;
          if (pick.offer(luma)) {
            await writePreview(image, path);
            return true;
          }
        } finally {
          image.dispose();
        }
      }
      return false;
    } finally {
      await s.close();
    }
  }
}
