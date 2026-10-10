@Tags(['gamedata'])
library;

import 'dart:io';

import 'package:mcsm_tool/src/episode_profile.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

String? _s1() {
  final path = Platform.environment['MCSM_S1'] ?? '../../s1';
  return Directory('$path/Archives').existsSync() ? path : null;
}

void main() {
  final dir = _s1();
  int sizeIn(GameVfs v, String name) => v.resolve(name)!.entry.size;

  test(
    'S1 Ep101 boot: the treehouse is Ep101; its sets; the Ep101 copies win',
    () {
      final inst = GameInstall.open(dir!);
      expect(
        inferEpisodeSet(inst, 'adv_forestTreehouse.scene'),
        'Minecraft101',
      );
      final male = episodeProfile(
        inst,
        'Minecraft101',
        jesse: JesseVoice.male,
        registry: MetaTypeRegistry.s1,
      );
      expect(male.enabledSets, {
        'Minecraft101',
        'UI',
        'Menu',
        'JesseMale',
        'JesseMale101',
        'JesseMaleChores101',
      });
      final global = GameVfs.mount(inst, tolerant: true);
      addTearDown(global.close);
      final ep = male.mount(inst);
      addTearDown(ep.close);
      // The prologue dialog and Jesse's prop differ between Ep101 and later episodes.
      expect(sizeIn(global, 'env_theEnd.dlog'), 60827);
      expect(sizeIn(ep, 'env_theEnd.dlog'), 2194);
      expect(sizeIn(global, 'skM1_jesse.prop'), 1581);
      expect(sizeIn(ep, 'skM1_jesse.prop'), 1319);
      // Unregistered archives stay out of an episode boot.
      expect(ep.mounts.where((m) => m.set == null), isEmpty);
    },
    skip: dir == null ? 'no s1 install' : false,
  );
}
