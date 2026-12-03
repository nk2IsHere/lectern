import 'dart:convert';
import 'dart:typed_data';

import 'package:fmod_bank/fmod_bank.dart' show FevBank;
import 'package:telltale/telltale.dart';

import '../slice/bank_map.dart';
import '../slice/slice_audio.dart';
import '../util.dart';

/// Converts the sound banks of the main menu's boot of [vfs] in the slice's
/// layout under `audio/`. They are the event names of the strings bank, the
/// banks of the project's and the menu's bank maps and the Master Bank. Each bank's folder
/// also holds `source.json` ([bankSourceJson]), which the slicer compares
/// before it takes the folder ([reusedBank]). [progress]
/// gets each bank's name before its conversion. Returns the banks written.
List<String> writeSetupAudio(
  GameVfs vfs,
  MetaTypeRegistry reg,
  void Function(String rel, List<int> bytes) write, {
  void Function(String bank)? progress,
}) {
  String jsonText(Object? v) => const JsonEncoder.withIndent(' ').convert(v);
  final names = {
    for (final copies in vfs.allCopies())
      copies.first.name.toLowerCase(): copies.first.name,
  };
  Uint8List raw(String name) {
    final c = vfs.resolve(name)!;
    return c.open().read(0, c.entry.size);
  }

  final stringsBank = names['master bank.strings.bank'];
  final stringsBytes = stringsBank == null ? null : raw(stringsBank);
  final strings = stringsBytes == null
      ? null
      : FevBank.parse(stringsBytes).strings;
  if (strings != null) {
    write(
      'audio/events.json',
      utf8.encode(jsonText({for (final e in strings.entries) e.guid: e.path})),
    );
    write(
      'audio/event_symbols.json',
      utf8.encode(
        jsonText({
          for (final e in strings.entries)
            hex64(telltaleEventSymbol(e.guid)): e.path,
        }),
      ),
    );
  }
  final banks = <String>{?names['master bank.bank']};
  // The project's and the menu's maps: an episode's map of the boot holds
  // its own banks, which the menu does not play.
  for (final map in [
    ?names['_project.soundeventbankmap'],
    ?names['menu.soundeventbankmap'],
  ]) {
    final c = vfs.resolve(map)!;
    banks.addAll(
      projectBanks(
        map,
        () => MetaFile.parse(c.open(), reg).root,
        (b) => names[b.toLowerCase()],
      ).banks.where((b) => b != stringsBank),
    );
  }
  final written = banks.toList()..sort();
  for (final b in written) {
    progress?.call(b);
    final bytes = raw(b);
    final dir = 'audio/banks/${safeFileName(b.substring(0, b.length - 5))}';
    final out = convertBank(bytes, b, strings);
    for (final (file, data) in out.files) {
      write('$dir/$file', data);
    }
    write('$dir/bank.json', utf8.encode(jsonText(out.json)));
    write('$dir/source.json', utf8.encode(bankSourceJson(bytes, stringsBytes)));
  }
  return written;
}
