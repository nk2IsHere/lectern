// The save slot of a run and its event log. The log also keeps the place at
// which each script of an episode began, from which a jump back to that
// script takes the choices that follow out of the log.
import '../lua/objects.dart' show symbolOfLua;
import '../session/session.dart';
import 'event_log.dart';

/// The stem of the save slot [slot], such as `saveslot2` of
/// `saveslot2.bundle`.
String slotStem(String slot) => slot.toLowerCase().replaceFirst(_bundle, '');
final _bundle = RegExp(r'\.bundle$');

/// The event log of the save slot [slot]
/// [SRC EventLog.lua EventLog_GetLogName].
String slotLogName(String slot) => '_${slotStem(slot)}_id.estore';

/// Matches the names of the save slot [slot]'s resources, its values, its
/// saves and its event log [SRC SaveLoad.lua].
RegExp slotNames(String slot) {
  final stem = RegExp.escape(slotStem(slot));
  return RegExp('^($stem\\.bundle|_${stem}_.*\\.(bundle|estore))\$');
}

extension SaveSlot on GameSession {
  // alloc-cold: at a script's start and at a jump
  /// The save slot that the game plays in.
  String get saveSlot => switch (prefs.get(_slotPref)?.value) {
    final String slot when slot.isNotEmpty => slot,
    _ => 'saveslot1.bundle',
  };

  // alloc-cold: at a script's start, a save of the log and a jump
  /// The event log of [saveSlot] with the marks of the scripts that began
  /// before its first event, or null before the game makes it.
  EventStore? slotLog() {
    final log = events.held(slotLogName(saveSlot));
    if (log == null || log.events.isEmpty) return log;
    for (final key in events.begun) {
      log.scripts.putIfAbsent(key, () => 0);
    }
    events.begun.clear();
    return log;
  }

  // alloc-cold: at a script's start
  /// Notes in the slot's log that [script] begins. A script that a save
  /// [loaded] keeps the place at which it first began.
  void markScript(String script, {required bool loaded}) {
    final log = slotLog(), key = scriptMark(script);
    if (log == null || log.events.isEmpty) {
      events.begun.add(key);
    } else if (!loaded || log.markOf(key) == null) {
      log.scripts[key] = log.events.last.id;
    }
  }

  // alloc-cold: at a script's start and at a jump
  /// The name of [script]'s mark in the slot's log. Episodes share names of
  /// scripts, such as `NextTimeOn`.
  String scriptMark(String script) =>
      '$bootEpisodeSet/${script.replaceFirst(_lua, '')}'.toLowerCase();
}

final _slotPref = symbolOfLua('Saved Game Bundle');
final _lua = RegExp(r'\.lua$', caseSensitive: false);
