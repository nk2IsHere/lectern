part of 'slice_job.dart';

extension _SliceAudioOut on SliceRun {
  void _voice() {
    // Audio: voice, the event table, the scene's banks.
    for (final w in (g.files['wav'] ?? const <String>{}).toList()..sort()) {
      final info = <String, Object?>{};
      asset(w, 'voice', () {
        final v = convertVoice(raw(w), w);
        final rel = 'audio/voice/${safeFileName(_stem(w))}.${v.ext}';
        write(rel, v.bytes);
        info.addAll({
          'numSamples': v.numSamples,
          'rate': v.rate,
          'channels': v.channels,
          'trailingBytes': v.trailingBytes,
        });
        return [rel];
      }, extra: info);
    }
  }

  void _banks() {
    final stringsBank = syms.nameOf(crc64OfName('Master Bank.strings.bank'));
    if (stringsBank != null) {
      asset(stringsBank, 'events', () {
        strings = FevBank.parse(raw(stringsBank)).strings;
        final table = strings!;
        for (final e in table.entries) {
          eventPaths[hex64(telltaleEventSymbol(e.guid))] = e.path;
        }
        write(
          'audio/events.json',
          utf8.encode(
            jsonText({for (final e in table.entries) e.guid: e.path}),
          ),
        );
        // The Telltale side: a SoundEventName symbol is crc64("{guid}").
        write(
          'audio/event_symbols.json',
          utf8.encode(
            jsonText({
              for (final e in table.entries)
                hex64(telltaleEventSymbol(e.guid)): e.path,
            }),
          ),
        );
        return ['audio/events.json', 'audio/event_symbols.json'];
      });
    }
    final banks = <String>{};
    void bankNames(Object? v) {
      switch (v) {
        case final MetaSymbol sym:
          final n = syms.nameOf(sym.crc);
          if (n != null && n.toLowerCase().endsWith('.bank')) banks.add(n);
        case final MetaObject o:
          o.fields.values.forEach(bankNames);
        case final List l:
          l.forEach(bankNames);
      }
    }

    for (final a in g.agents.where((a) => a.kind == AgentKind.scene)) {
      bankNames(chain.lookup(a.localProps, 'Scene Audio Event Banks')?.value);
    }
    if (syms.nameOf(crc64OfName('Master Bank.bank')) case final String m) {
      banks.add(m);
    }
    // The bank maps: banks the game loads globally (`mbLoadAllBanksGlobally`).
    // The exe loads every `*.soundeventbankmap` of the mounted sets, not
    // only the project's: `_Project` (Master Bank, Common, …), `Menu` (Menu,
    // Menu Streaming) and the episode's own `Minecraft10<n>` (10n, 10n
    // Streaming, 10n Music). Ep105's scenes list no "Scene Audio Event
    // Banks", so the episode's banks come only from its map. The strings
    // bank is read above, not converted.
    final bankMaps =
        [
          for (final n in fileNames)
            if (n.toLowerCase().endsWith('.soundeventbankmap')) n,
        ]..sort(
          (a, b) => a.startsWith('_') == b.startsWith('_')
              ? a.toLowerCase().compareTo(b.toLowerCase())
              : (a.startsWith('_') ? -1 : 1),
        );
    for (final bankMap in bankMaps.isEmpty ? <String?>[null] : bankMaps) {
      final project = projectBanks(
        bankMap,
        () => need(bankMap!).root,
        (b) => syms.nameOf(crc64OfName(b)),
      );
      warnings.addAll(project.warnings);
      banks.addAll(project.banks.where((n) => n != stringsBank));
      if (bankMap != null) record(bankMap, 'soundeventbankmap');
    }
    // The setup's look holds the menu's banks converted from the same
    // install, which the slice takes where they were made from these bytes.
    final setupBanks = '${mcsmPath('setup/ui')}/audio/banks';
    final stringsBytes = stringsBank == null ? null : raw(stringsBank);
    for (final b in banks.toList()..sort()) {
      final info = <String, Object?>{};
      asset(b, 'bank', () {
        final dirName = 'audio/banks/${safeFileName(_stem(b))}';
        final bytes = raw(b);
        final reused = reusedBank(
          '$setupBanks/${safeFileName(_stem(b))}',
          bytes,
          stringsBytes,
        );
        final out = reused ?? convertBank(bytes, b, strings);
        for (final (file, bytes) in out.files) {
          write('$dirName/$file', bytes);
        }
        write('$dirName/bank.json', utf8.encode(jsonText(out.json)));
        if (out.sampleErrors > 0 ||
            out.modelError != null ||
            out.eventProblems > 0) {
          // Converted, but not completely: failures stay visible (bank.json and
          // events.json have each).
          info.addAll({
            'status': 'partial',
            if (out.sampleErrors > 0) 'sampleErrors': out.sampleErrors,
            'modelError': ?out.modelError,
            if (out.eventProblems > 0) 'eventProblems': out.eventProblems,
          });
        }
        return [
          '$dirName/bank.json',
          for (final (file, _) in out.files) '$dirName/$file',
        ];
      }, extra: info);
    }
  }
}
