// The Licences tab's data: the licences of the code the player is built
// from, Flutter's licence registry with the notices of the code that the
// packages vendor or port.
import 'package:flutter/foundation.dart'
    show LicenseEntry, LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;

/// A package's licences for the Licences tab.
typedef MenuLicence = ({String package, String text});

/// Reads the licences of the registry into one entry per package in
/// alphabetical order, the package's distinct licences joined.
Future<List<MenuLicence>> readLicences() async {
  if (!_noticesAdded) {
    _noticesAdded = true;
    LicenseRegistry.addLicense(_vendoredNotices);
  }
  final byPackage = <String, Set<String>>{};
  await for (final l in LicenseRegistry.licenses) {
    final text = l is LicenseEntryWithLineBreaks
        ? licenceText(l.text)
        : [for (final p in l.paragraphs) p.text].join('\n\n');
    for (final p in l.packages) {
      (byPackage[p] ??= <String>{}).add(text);
    }
  }
  final names = byPackage.keys.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return [
    for (final n in names)
      (package: n, text: byPackage[n]!.join('\n\n* * *\n\n')),
  ];
}

/// A list item's first line: a bullet, a number or a letter in brackets.
final _item = RegExp(r'^(\*|-|•|\d+\.|\(?[a-z0-9]{1,3}\))\s');

/// [licence]'s text for the panel: its paragraphs, separated by empty
/// lines, keep an empty line between them; the lines that the file wraps
/// inside a paragraph join, and each list item starts on its own line.
String licenceText(String licence) => [
  for (final block in licence.split(RegExp(r'\n[ \t]*\n')))
    if (block.trim().isNotEmpty) _reflow(block),
].join('\n\n');

String _reflow(String block) {
  final out = StringBuffer();
  for (final line in block.split('\n')) {
    final t = line.trim();
    if (t.isEmpty) continue;
    if (out.isEmpty) {
      out.write(t);
    } else {
      out.write(_item.hasMatch(t) ? '\n$t' : ' $t');
    }
  }
  return out.toString();
}

var _noticesAdded = false;

/// The notices of the code that the packages vendor or port, by the name
/// the Licences tab lists them under, in the app's assets.
const _notices = {
  'ISPC Texture Compressor and bcdec': 'bc7',
  'libm (musl, FreeBSD and Sun)': 'libm',
  'Lua 5.2.3': 'lua',
  'minimp3': 'minimp3',
  'stb_vorbis': 'stb_vorbis',
  'flutter_scene shaders': 'flutter_scene',
  'Monocraft': 'monocraft',
  'prismarine': 'prismarine',
  'TelltaleToolKit version database': 'telltaletoolkit',
};

Stream<LicenseEntry> _vendoredNotices() async* {
  for (final MapEntry(key: name, value: file) in _notices.entries) {
    final text = await rootBundle.loadString('assets/notices/$file.txt');
    yield LicenseEntryWithLineBreaks([name], text);
  }
}
