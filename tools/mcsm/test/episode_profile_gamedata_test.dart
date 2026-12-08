@Tags(['gamedata'])
library;

import 'dart:io';

import 'package:mcsm_tool/src/slice/episode_profile.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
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
      final inst = GameInstall.open(dir!, seasons: baseProfiles());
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
      // In the scripts' enable order: it breaks equal-priority ties.
      expect(male.enabledSets.toList(), [
        'Minecraft101',
        'UI',
        'Menu',
        'JesseMale',
        'JesseMale101',
        'JesseMaleChores101',
      ]);
      final global = GameVfs.mount(inst, tolerant: true);
      addTearDown(global.close);
      final ep = male.mount(inst);
      addTearDown(ep.close);
      // The prologue dialog and Jesse's prop differ between Ep101 and later episodes.
      expect(sizeIn(global, 'env_theEnd.dlog'), 60827);
      expect(sizeIn(ep, 'env_theEnd.dlog'), 2194);
      expect(sizeIn(global, 'skM1_jesse.prop'), 1581);
      expect(sizeIn(ep, 'skM1_jesse.prop'), 1319);
      // The exe's winners (formats/telltale/resdesc.md "Resource sets in
      // GameApp.exe"): PC_P_M101 is constant, enabled at boot, so
      // it beats the male patch PC_P_J101 at the same priority 550.
      String winner(String n) => ep.resolve(n)!.mount.set!.name;
      expect(winner('env_theEnd.dlog'), 'PC_P_M101');
      expect(
        (
          winner('env_forestTreehouse.dlog'),
          sizeIn(ep, 'env_forestTreehouse.dlog'),
        ),
        ('PC_P_M101', 110671),
      );
      expect(
        (
          winner('env_foresttreehouse_english.landb'),
          sizeIn(ep, 'env_foresttreehouse_english.landb'),
        ),
        ('PC_P_M101', 50817),
      );
      // Unregistered archives stay out of an episode boot.
      expect(ep.mounts.where((m) => m.set == null), isEmpty);
    },
    skip: dir == null ? 'no s1 install' : false,
  );
}
