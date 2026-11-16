// The UI buttons' sounds and the dialog choices' crowd-play icons, traced
// in Minecraft2.exe (formats/s2/bindings.md, "Playback: buttons' sounds and
// choice icons").
import 'package:mcsm_runtime/mcsm_runtime.dart' show LuaSound;

import '../scenes/season.dart' show GameExe;
import '../session/session.dart';
import 'chores.dart' show choreFileOf;

/// The event GUID Symbol (16 hex digits) of a SoundEventName value, or null
/// when it names none.
String? _eventGuid(Object? v) => switch (v) {
  {'Baseclass_SoundEventNameBase': {'mEventGuid': {r'$sym': final String s}}}
      when s.isNotEmpty && s != '0000000000000000' =>
    s,
  _ => null,
};

/// Binds the S2 playback names into [ctx] (S2 sessions only).
// alloc-setup: binds once; its closures are what the scripts call.
void bindPlaybackApi(LuaContext ctx) {
  final s = ctx.session;
  final b = ctx.api.tracedIn(GameExe.minecraft2);

  // SoundGetGuidFromProperty(props, key): the event GUID of the set's
  // SoundEventName value under key (parents searched), as a Symbol; nil when
  // the key is missing, holds another type or names no event.
  b('SoundGetGuidFromProperty', (L) {
    final set = ctx.toPropSet(L.arg(1));
    final key = ctx.objects.symbols.luaToSymbol(L.toStr(2) ?? '');
    L.setTop(0);
    final v = set?.get(key);
    final guid = v != null && v.type.startsWith('SoundEventName')
        ? _eventGuid(v.value)
        : null;
    L.push(
      guid == null
          ? null
          : ctx.objects.symbols.push(
              BigInt.parse(guid, radix: 16).toSigned(64).toInt(),
            ),
    );
    return 1;
  });

  // SoundPlayEventByGuid(guid [, volume = 1 [, f = 0 [, scene]]]): plays
  // the event as a one-shot through the sound system's play, as
  // SoundPlayEventByName does with a name. The exe returns the event's
  // playback controller; ours returns nil (the buttons only return it on).
  b('SoundPlayEventByGuid', (L) {
    final n = L.getTop();
    final crc = ctx.objects.symbols.luaToSymbol(L.arg(1));
    final volume = n >= 2 && L.arg(2) is num
        ? (L.arg(2) as num).toDouble()
        : 1.0;
    L.setTop(0);
    final hex = BigInt.from(
      crc,
    ).toUnsigned(64).toRadixString(16).padLeft(16, '0');
    final event = crc == 0 ? null : s.slice.eventPath(hex);
    if (event != null) {
      s.runtime.luaSounds.add(LuaSound(event, volume));
      s.runtime.log.add(s.runtime.time, 'sound', {
        'event': event,
        'state': 'start',
      });
    }
    L.push(null);
    return 1;
  });

  // ChoreGoToPauseAndKill(chore, time [, agent, as …]): the chore played
  // at priority 9999999 with the remap pairs, set active at that time and
  // marked as at its end (flag 8), so it gives that one pose and its next
  // update ends it. Returns nothing.
  b('ChoreGoToPauseAndKill', (L) {
    final n = L.getTop();
    final file = choreFileOf(ctx, L.arg(1));
    final time = L.toNumber(2) ?? 0;
    final remap = <String, String>{};
    for (var i = 3; i < n; i += 2) {
      remap[L.toStr(i) ?? ''] = L.toStr(i + 1) ?? '';
    }
    L.setTop(0);
    if (file == null) return 0;
    final c = s.playChore(file, priority: 9999999, remap: remap);
    if (c == null) return 0;
    c
      ..setTime(time)
      ..play()
      ..markEnded();
    return 0;
  });
}
