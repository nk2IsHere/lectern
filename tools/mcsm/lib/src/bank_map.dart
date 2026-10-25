import 'package:telltale/telltale.dart';

/// The banks a `.soundeventbankmap` lists (`_Project`, `Menu`, `Minecraft10<n>`:
/// the exe loads every map of the mounted sets). The game loads every one of
/// them globally (`mbLoadAllBanksGlobally`), so a slice converts them besides
/// the scene's own.
///
/// [file] is the map's name in this mount (null when absent), [root] reads
/// it (and may throw), [mounted] maps `<bank>.bank` to its mounted name. Never
/// throws: a map that is absent, unreadable or lists nothing, and each listed
/// bank the mount lacks, is a warning; the slice then has the scene's banks.
({Set<String> banks, List<String> warnings}) projectBanks(
  String? file,
  Object? Function() root,
  String? Function(String bank) mounted,
) {
  const fallback = 'the scene\'s banks only';
  ({Set<String> banks, List<String> warnings}) none(String w) =>
      (banks: const {}, warnings: [w]);
  if (file == null) {
    return none('no _Project.soundeventbankmap in this mount: $fallback');
  }
  final Object? r;
  try {
    r = root();
  } on Object catch (e) {
    return none('$file is unreadable ($e): $fallback');
  }
  final map = r is MetaObject && r.type == 'SoundEventBankMap'
      ? r['mBankMap']
      : null;
  if (map is! MetaMap) {
    final type = r is MetaObject ? r.type : r.runtimeType;
    return none('$file has no SoundEventBankMap.mBankMap ($type): $fallback');
  }
  final banks = <String>{};
  final warnings = <String>[];
  for (final (_, list) in map.entries) {
    for (final b in (list is List ? list : const []).whereType<String>()) {
      final n = mounted('$b.bank');
      if (n == null) {
        warnings.add('$file lists $b.bank, which isn\'t in this mount');
      } else {
        banks.add(n);
      }
    }
  }
  if (banks.isEmpty) warnings.add('$file lists no mounted banks: $fallback');
  return (banks: banks, warnings: warnings);
}
