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

/// Renders the preview that Save Files asks for, one save at a time, of the
/// save whose panel has shown for [_settle]. An ask for another save
/// replaces the one that waits and stops a render under way once it has
/// stood as long. [drop] stops both. [onPreview] is called after each
/// preview written.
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

  /// The ask that waits.
  ({CatalogEntry entry, String store, MenuSave save})? _next;
  Timer? _wait;

  /// The preview being rendered, by its path.
  String? _rendering;

  /// The render under way stops at its next step.
  var _stop = false;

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
  /// of game time or [_longestWall] of the wall clock stops.
  static const _dt = 1 / 30;
  static const _longest = 30.0;
  static const _longestWall = Duration(seconds: 15);

  /// The time a save's panel shows before its preview renders. Moving
  /// over the list asks for each save on the way for a moment only.
  static const _settle = Duration(milliseconds: 700);

  /// Asks for the preview of [save] of the store [store], an episode of
  /// [entry]. Nothing happens when it is fresh, tried or rendering.
  void want(CatalogEntry entry, String store, MenuSave save) {
    final path = UserStore.previewPath(store, save.bundle);
    if (_closed || _tried.contains(path) || _rendering == path) return;
    final next = _next;
    if (next != null &&
        next.save.bundle == save.bundle &&
        next.store == store) {
      return;
    }
    _next = (entry: entry, store: store, save: save);
    _wait?.cancel();
    _wait = Timer(_settle, () {
      // The render under way is for a save no longer shown.
      if (_running) _stop = true;
      if (!_running) {
        _running = true;
        unawaited(_pump());
      }
    });
  }

  /// Forgets the ask that waits and stops the render under way, as Save
  /// Files closes.
  void drop() {
    _wait?.cancel();
    _next = null;
    if (_running) _stop = true;
  }

  /// Stops rendering, the render going on included, and forgets the asks.
  Future<void> close() async {
    _closed = true;
    drop();
    while (_running) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// Takes asks again after [close].
  void reopen() => _closed = false;

  Future<void> _pump() async {
    try {
      while (!_closed) {
        final job = _next;
        if (job == null) break;
        _next = null;
        _stop = false;
        final path = UserStore.previewPath(job.store, job.save.bundle);
        if (previewFresh(job.store, job.save.bundle)) continue;
        if (menuMemoryShort(_needMb) case final why?) {
          log('save preview: ${job.save.bundle} not rendered ($why)');
          break;
        }
        _rendering = path;
        final sw = Stopwatch()..start();
        try {
          final done = await _render(job.entry, job.store, job.save, path);
          // A stopped render may be asked again.
          if (done != null) _tried.add(path);
          log(
            'save preview: ${job.save.bundle} of ${job.entry.name} '
            '${switch (done) {
              true => 'rendered into $path',
              false => 'not rendered, only dark frames',
              null => 'stopped, its save no longer shown',
            }}'
            ' in ${sw.elapsedMilliseconds} ms',
          );
          if (done ?? false) {
            await FileImage(File(path)).evict();
            onPreview();
          }
        } on Object catch (e) {
          _tried.add(path);
          log('save preview: ${job.save.bundle} not rendered ($e)');
        } finally {
          _rendering = null;
        }
      }
    } finally {
      _running = false;
    }
  }

  /// Boots [entry] from [save] in a hidden session, plays it until
  /// [PreviewPick] picks a picture and writes that to [path]. Returns false
  /// when no picture was picked and null when the render was stopped.
  Future<bool?> _render(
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
      '--mods=off',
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
      final wall = Stopwatch()..start();
      var played = 0.0, next = 0.0;
      while (!s.finished && played < _longest && wall.elapsed < _longestWall) {
        if (_closed || _stop) return null;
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
