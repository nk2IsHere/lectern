// The sim's audio preload: what the game's own preload signals reach — DlgPreload's and
// ScenePreload's node chains, played chores and their nested chores — and the
// scene's sound modules are asked of the process-wide decoded-audio cache
// (prismarine_audio_out's PcmCache), which decodes them on native threads. The render
// isolate then finds them decoded. A change of the shown 3D scene is the
// cache's scene change.
import 'dart:convert';

import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_audio_out/mcsm_audio_out.dart'
    show mapBankAudio, mapSliceAudio;
import 'package:mcsm_chore/mcsm_chore.dart' show ResourceData, ResourceKind;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_audio_out/prismarine_audio_out.dart' show PcmCache;

/// The decoded-audio cache's budget in real time (bytes): 256 MB holds what
/// a scene of Ep203's route wants (the voice lines ahead and their music);
/// the cache's own default, 512 MB, filled to it, a sixth of a 16 GB
/// machine's memory. `PRISMARINE_PCM_BUDGET=<MB>` sets another.
final realTimePcmBudget = PcmCache.budgetFromEnvironment(256 << 20);

class SimAudioPreload {
  SimAudioPreload(this.game, SliceAudio audio, {required this.sceneChanged})
    : _symbols = audio.symbols,
      prefetch = AudioPrefetch(
        audio.banks,
        slice: game.slice.root,
        want: (p) => PcmCache.want(p),
      ) {
    mapSliceAudio(game.slice.root);
    mapBankAudio(audio.extraBanks);
  }

  final GameSession game;
  final AudioPrefetch prefetch;
  final Map<String, String> _symbols;

  /// Tells the mixer to let go of its sources no live sound can play (the
  /// native mixer's bindings, the render isolate's memos).
  final void Function() sceneChanged;

  String? _shown;

  /// Game seconds between the mixer's let-gos within one shown scene: a
  /// source holds its cache entry while bound, so a long scene (Fred Town,
  /// an hour) would hold every sound it played past the cache's budget.
  static const _releaseEvery = 30.0;
  double _releasedAt = 0;

  /// Starts asking: chores the preloader reaches ask for their sounds.
  void attach() {
    game.preloader?.onAudio = resource;
  }

  /// Stops asking (a fast-forward).
  void detach() {
    game.preloader?.onAudio = null;
  }

  /// A chore's sound resource (the bridge's resolution, `_startChore`).
  void resource(ResourceData r) {
    switch (r.kind) {
      case ResourceKind.languageRes:
        if (game.slice.line(r.nameCrc)?.voice case final String v) {
          prefetch.voice(game.slice.voiceFile(v));
        }
      case ResourceKind.soundEvent:
        final p = game.slice.eventPath(r.nameCrc) ?? _symbols[r.nameCrc];
        if (p != null) prefetch.event(p);
      default:
    }
  }

  /// After a game tick, before the extractor takes the frame's requests:
  /// ScenePreload's scenes ask for their modules' sounds; a new shown 3D
  /// scene is a scene change.
  void afterTick() {
    for (final r in game.preloadRequests) {
      scene(r);
    }
    final shown = _shownScene();
    final now = game.runtime.time;
    if (shown == null || shown == _shown) {
      // Within a scene only the mixer lets go (sounds started again bind
      // again: a hit while the cache keeps them); the cache's generations
      // stay the scenes'.
      if (now - _releasedAt >= _releaseEvery || now < _releasedAt) {
        _releasedAt = now;
        sceneChanged();
      }
      return;
    }
    final first = _shown == null;
    _shown = shown;
    _releasedAt = now;
    if (!first) {
      _gen++;
      PcmCache.sceneChanged();
      prefetch.sceneChanged();
      sceneChanged();
    }
    scene(shown);
  }

  /// The player's shown scene (firstDrawn3dScene; a single-scene slice:
  /// the first active scene).
  String? _shownScene() => !game.slice.isEpisode
      ? game.scenes.active.firstOrNull?.name
      : firstDrawn3dScene(game.slice, [
          for (final s in game.scenes.active)
            (name: s.name, hidden: s.hidden, renderPriority: s.renderPriority),
        ]);

  static const _modules = {
    'module_soundevent_emitter.prop',
    'module_sound_music_interface.prop',
    'module_sound_ambience_interface.prop',
  };

  /// Scenes asked for per scene change ([_gen]).
  final _scenesAsked = <String>{};
  int _gen = 0;

  /// [name]'s sound modules (event emitters, music, ambience: the bridge's
  /// modules): the events their scene values and props name.
  void scene(String name) {
    final key = '${name.toLowerCase()}#$_gen';
    if (!_scenesAsked.add(key)) return;
    final l = name.toLowerCase();
    for (final a in game.slice.allAgents) {
      if (a.scene?.toLowerCase() != l) continue;
      final props = [
        for (final p in (a.json['props'] as List? ?? const []))
          '$p'.toLowerCase(),
      ];
      if (!props.any(_modules.contains)) continue;
      _walk(a.json['keys']);
      for (final p in props) {
        _walk(game.slice.prop(p));
      }
    }
  }

  void _walk(Object? v) {
    switch (v) {
      case {
        'Baseclass_SoundEventNameBase': {
          'mEventGuid': {r'$sym': final String s},
        },
      }:
        if (s != '0000000000000000') {
          final p = _symbols[s] ?? game.slice.eventPath(s);
          if (p != null) prefetch.event(p);
        }
      case {'file': final String f} when f.toLowerCase().endsWith('.ambience'):
        _ambience(f);
      case final Map m:
        for (final e in m.values) {
          if (e is Map || e is List) _walk(e);
        }
      case final List l:
        for (final e in l) {
          if (e is Map || e is List) _walk(e);
        }
    }
  }

  final _ambiences = <String, Object?>{};

  void _ambience(String file) {
    final root = _ambiences.putIfAbsent(file.toLowerCase(), () {
      final f = sliceGameFile(game.slice.root, 'json/ambience/$file.json');
      if (f == null) return null;
      return (jsonDecode(f.readAsString()) as Map)['root'];
    });
    _walk(root);
  }
}
