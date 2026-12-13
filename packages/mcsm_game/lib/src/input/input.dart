// The input path (see formats/telltale/engine-api/input.md): input maps
// loaded from the slice, their activation (InputMapper::SetActive; the
// pending list merged at dispatch), the event queue with the platform remap
// and the event's mapping lookup (HandleEvent). The session dispatches at
// frame step 6 (`input_dispatch.dart`).
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import '../scenes/scenes.dart';

/// One engine input event (RawEvent: code, type, x, y, controller, agent,
/// target list). x, y are normalized render-area coordinates.
class InputEvent {
  InputEvent(
    this.code,
    this.type, {
    this.x = 0,
    this.y = 0,
    this.controller = -1,
    this.agent,
    this.targets,
  });
  final int code, type;
  final double x, y;
  final int controller;
  final GameAgent? agent;

  /// Only these mappers (lower-cased names) see it: the merge-time roll-on.
  final Set<String>? targets;

  InputEvent withCode(int c) => InputEvent(
    c,
    type,
    x: x,
    y: y,
    controller: controller,
    agent: agent,
    targets: targets,
  );
}

/// An `InputMapper::EventMapping`, with its cached handler (+0x24).
class InputMapping {
  InputMapping(this.code, this.type, this.handler, this.controller);
  final int code, type;
  final String handler;
  final int controller;

  /// The resolved Lua function; null means "look it up at the next match"
  /// (a nil global stores LUA_REFNIL = 0).
  Object? cached;
}

/// The platform remap: each platform code fans out, in order.
const platformRemap = <int, List<int>>{
  0x1080: [0x330, 0x300],
  0x1081: [0x331, 0x301],
  0x1100: [0x200, 0x300],
  0x1101: [0x201, 0x301],
  0x1102: [0x202],
  0x1103: [0x203],
  0x1104: [0x204],
  0x1105: [0x205],
  0x1109: [0x206],
  0x1108: [0x207],
  0x1106: [0x208],
  0x1107: [0x209],
  0x110a: [0x20a],
  0x110b: [0x20b],
  0x110c: [0x20f],
  0x110d: [0x20e],
  0x110e: [0x20c],
  0x110f: [0x20d],
};

/// The abstract codes the remap posts (its target bitset).
final remapTargets = {for (final l in platformRemap.values) ...l};

/// `InputPlatformSupportsEvent`: a remap target is supported —
/// the pad's buttons 0x200–0x20f only with a pad found, touch gestures
/// 0x500–0x519 never; any other code only if it is a stick or the trigger
/// (with a pad) or the mouse move. [triggerButtons] false answers the
/// trigger codes 0x208 and 0x209 as unsupported.
bool platformSupportsEvent(
  int c, {
  required bool hasJoystick,
  bool triggerButtons = true,
}) {
  if (c < 0x1000 && remapTargets.contains(c)) {
    if (c == 0x208 || c == 0x209) return hasJoystick && triggerButtons;
    if (c >= 0x200 && c <= 0x20f) return hasJoystick;
    if (c >= 0x500 && c <= 0x519) return false;
    return true;
  }
  if (c >= 0x400 && c <= 0x402) return hasJoystick;
  return c == 0x310;
}

/// The input maps, the active and pending lists, and the event queue.
class InputMappers {
  /// [dir] holds `<Name>.imap.json` records (the slice's `json/imap`).
  InputMappers([this.dir, void Function(String)? log])
    : _log = log ?? ((_) {}),
      _slice = null;

  /// The records of [slice]'s `json/imap`, an episode's and its season's
  /// (sliceEntries).
  InputMappers.ofSlice(String slice, [void Function(String)? log])
    : dir = null,
      _log = log ?? ((_) {}),
      _slice = slice;
  final String? dir;
  final String? _slice;
  final void Function(String) _log;

  /// Head → tail: the dispatch order (oldest activation first).
  final active = <String>[];

  /// Activated since the last dispatch; merged at its tail.
  final pending = <String>[];

  /// The queued events (the exe's RawEvent array).
  final queue = <InputEvent>[];

  /// The pressed event codes (InputMapperKeyPressed): a begin adds its
  /// code, an end removes it, as each queued event is dispatched; a mouse
  /// move (0x400, 0x401) with no motion adds nothing
  /// ([EngineRules.mapperNotesPressed]; formats/s2/bindings.md "Input").
  final pressedCodes = <int>{};

  /// The pressed set's step for one dispatched event.
  void notePressed(int code, int type, double x, double y) {
    if (type == 1) {
      pressedCodes.remove(code);
      return;
    }
    if (type != 0 || pressedCodes.contains(code)) return;
    bool still(double v) =>
        v >= -9.999999974752427e-7 && v <= 9.999999974752427e-7;
    if ((code == 0x400 || code == 0x401) && still(x) && still(y)) return;
    pressedCodes.add(code);
  }

  final _maps = <String, List<InputMapping>>{};

  /// A snapshot of the maps' state: the active and pending lists, the
  /// queue, and every loaded map's mappings with their cached handlers.
  void snapWrite(SnapWriter w) {
    w
      ..strs(active)
      ..strs(pending)
      ..list(queue, w.ref)
      ..map(_maps, w.str, (l) {
        w.list(l, (m) {
          w
            ..int_(m.code)
            ..int_(m.type)
            ..str(m.handler)
            ..int_(m.controller)
            ..value(m.cached);
        });
      });
  }

  void snapRead(SnapReader r) {
    r.listInto(active, r.str);
    r.listInto(pending, r.str);
    r.listInto(queue, r.ref<InputEvent>);
    r.mapInto(
      _maps,
      r.str,
      () => r.list(
        () =>
            InputMapping(r.int_(), r.int_(), r.str(), r.int_())
              ..cached = r.value(),
      ),
    );
  }

  Map<String, GameFile>? _files;

  /// A map's name as the lists keep it: lower-cased, with `.imap`.
  static String key(String name) {
    final n = name.toLowerCase();
    return n.endsWith('.imap') ? n : '$n.imap';
  }

  /// [name]'s mappings, loaded on first use (none for a map the slice lacks).
  List<InputMapping> mappings(String name) => _maps.putIfAbsent(key(name), () {
    final f = (_files ??= _index())[key(name)];
    if (f == null) return [];
    try {
      final root = (jsonDecode(f.readAsString()) as Map)['root'] as Map;
      return [
        for (final m
            in (root['mMappedEvents'] as List? ?? const []).cast<Map>())
          InputMapping(
            (m['mInputCode'] as num).toInt(),
            (m['mEvent'] as num).toInt(),
            m['mScriptFunction'] as String? ?? '',
            (m['mControllerIndexOverride'] as num?)?.toInt() ?? -1,
          ),
      ];
    } on Object catch (e) {
      // A bad record maps nothing (silent to Lua, named for us).
      _log('ScriptError: ${f.baseName}: unreadable input map: $e');
      return [];
    }
  });

  // alloc-cold: once per set of input maps.
  Map<String, GameFile> _index() {
    final d = dir == null ? null : Directory(dir!);
    final files = _slice != null
        ? sliceFiles(_slice, 'json/imap')
        : d != null && d.existsSync()
        ? [
            for (final f in listSlashed(d).whereType<File>())
              GameFile.file(f.path),
          ]
        : const <GameFile>[];
    return {
      for (final f in files)
        if (f.baseName.toLowerCase().endsWith('.imap.json'))
          f.baseName.substring(0, f.baseName.length - 5).toLowerCase(): f,
    };
  }

  /// The mappings of the map [key], a name of [active] or [pending], as
  /// loaded. Null for a map not loaded yet. It reads no file.
  List<InputMapping>? loaded(String key) => _maps[key];

  /// The +0x38 flag: true from activation on, even while pending.
  bool isActive(String map) {
    final k = key(map);
    return active.contains(k) || pending.contains(k);
  }

  /// `SetActive`: no change is a no-op; any change drops the map's cached
  /// handlers; on → pending (tail); off → out of both lists.
  void setActive(String map, bool on) {
    final k = key(map);
    if (isActive(k) == on) return;
    for (final m in mappings(k)) {
      m.cached = null;
    }
    active.remove(k);
    pending.remove(k);
    if (on) pending.add(k);
  }

  /// `InputMapperDeactivateAll`: the active list only.
  void deactivateAll() {
    for (final k in [...active]) {
      setActive(k, false);
    }
  }

  /// The start of a dispatch: pending maps join the active tail, FIFO;
  /// returns them.
  List<String> mergePending() {
    final merged = [...pending];
    active.addAll(pending);
    pending.clear();
    return merged;
  }

  /// Every map's cached handlers dropped (a closed Lua state's refs). Only
  /// pending maps can still have any at a shutdown and they have none (see
  /// GameSession._shutdown), so this guards the state rather than changing
  /// it.
  void dropHandlers() {
    for (final l in _maps.values) {
      for (final m in l) {
        m.cached = null;
      }
    }
  }

  /// `InputMapperClear`: every mapping of [map] destroyed.
  void clear(String map) => mappings(map).clear();
}
