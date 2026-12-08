@Tags(['gamedata'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fmod_bank/fmod_bank.dart' show FevBank;

import 'package:mcsm_tool/src/setup/setup_ui.dart';
import 'package:mcsm_tool/src/slice/slice_audio.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

String? _install(String env, String fallback) {
  final path = Platform.environment[env] ?? fallback;
  return Directory('$path/Archives').existsSync() ? path : null;
}

void main() {
  for (final (season, env) in [('s1', 'MCSM_S1'), ('s2', 'MCSM_S2')]) {
    final dir = _install(env, '../../$season');
    test("the setup look of $season holds its menu's fonts and sounds, "
        'which the slicer takes as it converts them', () {
      final tmp = Directory.systemTemp.createTempSync('mcsm_setup_ui');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final out = '${tmp.path}/ui';
      final inst = GameInstall.open(dir!);
      final lines = <String>[];
      writeSetupUi(
        inst,
        out,
        textures: const [],
        fonts: const ['mojangBitmap_small'],
        audio: true,
        log: lines.add,
      );
      expect(jsonDecode(File('$out/ui.json').readAsStringSync()), {
        'season': season,
        'from': dir,
        'textures': 'ktx2',
      });
      expect(File('$out/fonts/mojangBitmap_small.json').existsSync(), isTrue);
      expect(
        File('$out/textures/mojangBitmap_small_page0.ktx2').existsSync(),
        isTrue,
      );
      expect(Directory('$out/fonts/mojangBitmap_small').existsSync(), isFalse);
      expect(File('$out/audio/events.json').existsSync(), isTrue);
      expect(lines, contains('progress: setup sounds Common.bank'));
      // The Master Bank, as the slicer converts it from the same bytes.
      final vfs = GameVfs.mount(inst, tolerant: true);
      addTearDown(vfs.close);
      Uint8List raw(String n) {
        final c = vfs.resolve(n)!;
        return c.open().read(0, c.entry.size);
      }

      final bank = raw('Master Bank.bank');
      final stringsBytes = raw('Master Bank.strings.bank');
      final made = convertBank(
        bank,
        'Master Bank.bank',
        FevBank.parse(stringsBytes).strings,
      );
      final reused = reusedBank(
        '$out/audio/banks/Master Bank',
        bank,
        stringsBytes,
      )!;
      expect(reused.json, made.json);
      expect(
        [for (final (n, _) in reused.files) n],
        [for (final (n, _) in made.files) n],
      );
      for (var i = 0; i < made.files.length; i++) {
        expect(reused.files[i].$2, made.files[i].$2);
      }
      expect(
        reusedBank('$out/audio/banks/Master Bank', bank, null),
        isNull,
        reason: 'another strings bank names the events otherwise',
      );
    }, skip: dir == null ? 'set $env to the install' : false);
  }
}
