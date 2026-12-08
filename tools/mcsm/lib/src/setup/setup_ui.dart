import 'dart:convert';
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';

import '../slice/episode_profile.dart';
import '../slice/slice_job.dart' show writeMenuSlice;
import '../util.dart';
import 'setup_audio.dart';

/// The form of the setup look's textures that `ui.json` records. A player
/// makes a look of another form again.
const setupTexturesForm = 'ktx2';

/// The version of the menu's records that `ui.json` records as `menu`. A
/// player makes a folder of another version again.
const setupMenuVersion = 1;

/// Writes the files of the setup's look from the main menu's boot of [inst]
/// into [out]. They are each of its fonts of [fonts], or every font, as
/// `fonts/<name>.json` with its pages as `textures/<name>_page<i>.ktx2`, the
/// [textures] that the boot holds as `textures/<name>.ktx2`, with [audio]
/// the sound banks of its menu under `audio/`, with [menu] the records that a
/// session reads the menu's texts, saves and prefs from ([writeMenuSlice]),
/// and `ui.json` with the season, the form of its textures
/// ([setupTexturesForm]) and with [menu] its version ([setupMenuVersion]).
/// The folder is made beside [out] and renamed into its place. Returns the
/// textures that the boot lacks.
Future<List<String>> writeSetupUi(
  GameInstall inst,
  String out, {
  required List<String> textures,
  List<String> fonts = const [],
  bool audio = false,
  bool menu = false,
  void Function(String line)? log,
}) async {
  final tmp = Directory('$out.making');
  if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  final reg = MetaTypeRegistry.of(inst.profile);
  final vfs = episodeProfile(
    inst,
    'Menu',
    jesse: JesseVoice.male,
    registry: reg,
  ).mount(inst);
  final missing = <String>[];
  void write(String rel, List<int> bytes) => File('${tmp.path}/$rel')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(bytes);
  // The slicer's form of JSON, so a font reads as the game folder's does.
  String jsonText(Object? v) => const JsonEncoder.withIndent(' ').convert(v);
  MetaFile? read(String name) {
    final c = vfs.resolve(name);
    return c == null ? null : MetaFile.parse(c.open(), reg);
  }

  try {
    final wanted = {for (final f in fonts) '${f.toLowerCase()}.font'};
    final names = {
      for (final copies in vfs.allCopies())
        if (copies.first.name.toLowerCase() case final n
            when n.endsWith('.font') && (wanted.isEmpty || wanted.contains(n)))
          copies.first.name,
    }.toList()..sort();
    for (final n in names) {
      final c = convertFont(read(n)!);
      final stem = safeFileName(n.substring(0, n.length - '.font'.length));
      for (var i = 0; i < c.pages.length; i++) {
        write('textures/${fontPageStem(stem, i)}.ktx2', c.pages[i]);
      }
      write('fonts/$stem.json', utf8.encode(jsonText(c.json)));
    }
    for (final t in textures) {
      final f = read('$t.d3dtx');
      if (f == null) {
        missing.add(t);
        continue;
      }
      write(
        'textures/${safeFileName(t)}.ktx2',
        textureKtx2File(TextureInfo.fromMeta(f)),
      );
    }
    if (audio) {
      final banks = writeSetupAudio(
        vfs,
        reg,
        write,
        progress: (b) => log?.call('progress: setup sounds $b'),
      );
      log?.call('setup ui: ${banks.length} sound banks');
    }
    if (menu) {
      log?.call('progress: setup menu texts');
      final r = await writeMenuSlice(inst.dir, tmp.path);
      log?.call(
        'setup ui: the menu\'s records, ${r.converted} files'
        '${r.failed == 0 ? '' : ', ${r.failed} failed'}',
      );
    }
    write(
      'ui.json',
      utf8.encode(
        jsonText({
          'season': inst.profile.season,
          'from': inst.dir,
          'textures': setupTexturesForm,
          if (menu) 'menu': setupMenuVersion,
        }),
      ),
    );
  } finally {
    vfs.close();
  }
  final dir = Directory(out);
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  tmp.renameSync(out);
  return missing;
}
