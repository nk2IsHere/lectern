// The event-log API (formats/telltale/engine-api/saves.md, "Event logs"): Lua's
// events, the named logs over stores, and the queries and truncation the save
// and choice scripts (NamedEventLog.lua, SaveLoad.lua, ChoiceStats.lua,
// Menu_EpisodeSelect.lua) make.
import 'package:mcsm_lua/mcsm_lua.dart';

import '../persist/event_log.dart';
import '../session/session.dart';

// alloc-setup: binds once; its closures are what the scripts call.
void bindEventLogApi(LuaContext ctx) {
  final s = ctx.session;
  final o = ctx.objects;
  final b = ctx.api.bind;
  final logs = s.events;

  /// A store argument: a resource name (or handle) → its file name. A name
  /// without an extension is the store's: S2's scripts query the slot's log
  /// by `EventLog_GetLogName()` alone (Menu_Stats.lua, SaveFileImporter.lua)
  /// and Minecraft2.exe answers from `<name>.estore` (formats/telltale/
  /// engine-api/saves.md "Event logs").
  String? storeFile(Object? v) {
    final h = o.handleOf(v);
    final f = h?.file ?? (h != null ? s.fileOfCrc(h.crc) : null);
    if (f != null) return resourceFileOf(f);
    if (v is String) {
      return resourceFileOf(v.contains('.') ? v : '$v.estore');
    }
    return null;
  }

  /// An existing store: one the user store or `Create` made, or a shipped
  /// one in the slice.
  EventStore? storeOf(Object? v) {
    final f = storeFile(v);
    if (f == null) return null;
    if (s.resources.createdResources.contains(f.toLowerCase())) {
      return logs.ensureStore(f);
    }
    return logs.store(f);
  }

  /// A Lua value as the logger stores it: a number, or a string that
  /// converts to one, is a double; anything else is its Symbol (LuaToSymbol:
  /// strings by their text, nil → 0).
  LoggedValue value(LuaThread L, int i) {
    final n = L.toNumber(i);
    if (n != null) return LoggedValue.number(n);
    return LoggedValue.symbol(o.symbols.luaToSymbol(L.arg(i)));
  }

  // CreateEventLogEvent(tag, value[, bTime]): one event, the
  // tag the key; with a third true argument "Time" too. No results.
  b('CreateEventLogEvent', (L) {
    final key = o.symbols.luaToSymbol(L.arg(1));
    final v = value(L, 2);
    final time = L.top >= 3 && _truthy(L.arg(3));
    L.setTop(0);
    logs.event(key, v, frame: s.frame, time: time ? s.clock : null);
    return 0;
  });

  // EventLogActive(name).
  b('EventLogActive', (L) {
    final name = (L.toStr(1) ?? '').toLowerCase();
    L.setTop(0);
    L.push(logs.logs.containsKey(name));
    return 1;
  });

  // EventLogCreate(name, tags, resource, pageSize): a log over
  // the store at the resource, keeping the tags' keys. NamedEventLog.lua checks
  // EventLogActive first.
  b('EventLogCreate', (L) {
    final name = L.toStr(1) ?? '';
    final tags = <int>{};
    if (L.arg(2) case final LuaTable t) {
      for (var i = 1; t.getInt(i) != null; i++) {
        tags.add(o.symbols.luaToSymbol(t.getInt(i)));
      }
    }
    final file = storeFile(L.arg(3));
    final pageSize = L.toNumber(4)?.toInt();
    L.setTop(0);
    if (name.isEmpty || file == null) return 0;
    final store = logs.ensureStore(file);
    if (pageSize != null) store.pageSize = pageSize;
    logs.logs.putIfAbsent(
      name.toLowerCase(),
      () => NamedEventLog(name, store, tags),
    );
    return 0;
  });

  // EventLogRemove(name): the log goes; its store stays.
  b('EventLogRemove', (L) {
    logs.logs.remove((L.toStr(1) ?? '').toLowerCase());
    L.setTop(0);
    return 0;
  });

  // EventLogAddTags(name, tags, uploadTags).
  b('EventLogAddTags', (L) {
    final log = logs.logs[(L.toStr(1) ?? '').toLowerCase()];
    final t = L.arg(2);
    if (log != null && t is LuaTable) {
      for (var i = 1; t.getInt(i) != null; i++) {
        log.tags.add(o.symbols.luaToSymbol(t.getInt(i)));
      }
    }
    L.setTop(0);
    return 0;
  });

  // QueryEventLog(store, {{tag=, data=}, …}): a new table of
  // {id, tag (the CRC as "%llu"), data} per match (QueryEventLog's loop,
  // EventLogger.query); empty when the store doesn't exist. A data Symbol
  // comes back as a Symbol (PushTypedValue), a number as a number.
  b('QueryEventLog', (L) {
    final store = storeOf(L.arg(1));
    final queries = <(int, LoggedValue?)>[];
    if (L.arg(2) case final LuaTable list) {
      Object? k;
      while (true) {
        final kv = list.next(k);
        if (kv == null) break;
        final q = kv.$2;
        k = kv.$1;
        if (q is! LuaTable) continue;
        final tag = o.symbols.luaToSymbol(q.get('tag'));
        final d = q.get('data');
        LoggedValue? data;
        if (d != null) {
          final n = d is double
              ? d
              : d is String
              ? stringToNumber(d)
              : null;
          data = n != null
              ? LoggedValue.number(n)
              : LoggedValue.symbol(o.symbols.luaToSymbol(d));
        }
        queries.add((tag, data));
      }
    }
    L.setTop(0);
    final out = LuaTable();
    if (store != null) {
      var i = 1;
      for (final (id, tag, v) in logs.query(store, queries)) {
        out.setInt(
          i++,
          LuaTable()
            ..set('id', id.toDouble())
            ..set('tag', BigInt.from(tag).toUnsigned(64).toString())
            ..set('data', switch (v.kind) {
              0 => o.symbols.push(v.value as int),
              1 => (v.value as int).toDouble(),
              _ => v.value as double,
            }),
        );
      }
    }
    L.push(out);
    return 1;
  });

  // DeleteAllEventsAfterEvent(store, tag, value[, inclusive]):
  // EventStore.deleteAfter; lua_settop 0.
  b('DeleteAllEventsAfterEvent', (L) {
    final store = storeOf(L.arg(1));
    final key = o.symbols.luaToSymbol(L.arg(2));
    final v = value(L, 3);
    final inclusive = L.top >= 4 && _truthy(L.arg(4));
    L.setTop(0);
    store?.deleteAfter(key, v, inclusive: inclusive);
    return 0;
  });

  // ForceEventLogFlushPage(name): writes the log's open page to
  // disk; the stores here are whole, so nothing changes.
  // EventLogIsPaused(name), EventLogSetPaused(name, b): a named log's
  // pause (SaveLoad.lua's skip to an episode pauses the menu's session
  // log, which no episode session creates); an unknown log is not paused.
  b('EventLogIsPaused', (L) {
    // alloc: a menu's call (the skip to an episode), no frame's
    final log = logs.logs[(L.toStr(1) ?? '').toLowerCase()];
    L.setTop(0);
    L.push(log?.paused ?? false);
    return 1;
  });
  b('EventLogSetPaused', (L) {
    // alloc: a menu's call (the skip to an episode), no frame's
    final log = logs.logs[(L.toStr(1) ?? '').toLowerCase()];
    final paused = _truthy(L.arg(2));
    L.setTop(0);
    log?.paused = paused;
    return 0;
  });

  b('ForceEventLogFlushPage', (L) {
    L.setTop(0);
    return 0;
  });
}

/// `lua_toboolean`.
bool _truthy(Object? v) => v != null && v != false;
