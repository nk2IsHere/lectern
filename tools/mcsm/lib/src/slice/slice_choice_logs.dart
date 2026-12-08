// The shipped choice logs an episode's Lua can read (docs/formats/
// metastream-and-files.md "Event stores"; lua-and-resdesc.md "Episode
// boot"): ChoiceStats.lua's processExpressions reads, for every episode the
// slot skipped, its log of Set A (Generated Choices ID 1) or Set B (ID 2),
// and Menu_EpisodeSelect_GenerateChoices(n) marks only the episodes before
// n as skipped. So episode n's slice carries the declared choice logs of
// its season's episodes before it and the pages each store names.
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:telltale/telltale.dart';

/// The `.estore` names of the logs that episode [number] of its season
/// (its `Episode - Number`, such as 103) can read: the declared choice logs
/// of the season's [episodes] before it, resolved in the boot by [resolve]
/// (a name in any case to its file name).
List<String> generatedChoiceLogs(
  int number,
  String? Function(String name) resolve, {
  required List<DeclaredSlice> episodes,
}) => [
  for (final e in episodes.take(number % 100 - 1))
    for (final n in expandNamePatterns(e.choiceLogs)) ?resolve(n),
];

/// The page files (`.epage`) an `EventStorage` root names, by [nameOf].
List<String> eventStorePages(MetaObject store, String? Function(int) nameOf) =>
    [
      for (final e in (store['mPages'] as List).cast<MetaObject>())
        if (_handleCrc(e['mhPage']) case final crc?) ?nameOf(crc),
    ];

int? _handleCrc(Object? h) => switch (h) {
  MetaHandle(:final crc) => crc,
  MetaHandleBase(:final crc) => crc,
  MetaObject(:final fields) => _handleCrc(fields.values.firstOrNull),
  _ => null,
};

/// The runtime form of a store (`estores/<name>.json`, read by mcsm_game's
/// EventLogs): every event of its flushed pages and its open page, in
/// store order, with the data the logger kept. Values are `{"sym": <crc hex>}`
/// (a Symbol: Lua strings are logged as Symbols), `{"int": n}` or
/// `{"num": x}`; [names] adds a `"name"` where the files' debug strings
/// know one.
Map<String, Object?> eventStoreJson(
  String name,
  MetaObject store,
  List<MetaObject> pages,
  SymbolNames names,
) {
  // Store order (the pages as `mPages` lists them, then the open page),
  // not id order: an event that ended inside an open one is stored first
  // but numbered after it (see formats/telltale/engine-api/saves.md "Event
  // logs").
  final events = <MetaObject>[
    for (final p in pages) ...(p.extra['events'] as List).cast<MetaObject>(),
    if (store.extra['page'] case final MetaObject open)
      ...(open.extra['events'] as List).cast<MetaObject>(),
  ];
  Map<String, Object?> sym(int crc) => {
    'sym': hex64(crc),
    'name': ?names.nameOf(crc),
  };
  return {
    'name': name,
    'lastEventId': store['mLastEventID'],
    'pageSize': store['mEventStoragePageSize'],
    'events': [
      for (final e in events)
        {
          'id': e['mEventID'],
          'data': [
            for (final d in (e.extra['data'] as List).cast<EventEntry>())
              {
                'key': sym(d.key.crc),
                'values': [
                  for (final v in d.values)
                    switch (v.value) {
                      final MetaSymbol s => sym(s.crc),
                      final int i => {'int': i},
                      final double x => {'num': x},
                      _ => null,
                    },
                ],
              },
          ],
        },
    ],
  };
}

/// [set]'s "Episode - Number" (Minecraft102.prop: 102), through its prop
/// chain; null when the config has none.
int? episodeNumberOf(
  Object? Function(String name) root,
  String? Function(int crc) nameOf,
  String set,
) {
  MetaPropertySet? load(int crc) {
    final n = nameOf(crc);
    final r = n == null ? null : root(n);
    return r is MetaPropertySet ? r : null;
  }

  final config = root('$set.prop');
  if (config is! MetaPropertySet) return null;
  final v = PropChain(load).lookup(config, 'Episode - Number')?.value;
  return v is num ? v.toInt() : null;
}
