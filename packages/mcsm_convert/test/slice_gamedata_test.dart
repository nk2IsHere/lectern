@Tags(['gamedata'])
library;

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import 'support/gamedata.dart';

/// Walk-only input over the real install (writes nothing).
class _VfsInput implements SliceInput {
  _VfsInput(this.vfs)
    : names = MapSymbolNames([for (final c in vfs.allCopies()) c.first.name]);
  final GameVfs vfs;
  final MapSymbolNames names;
  final _props = <String, Object?>{};
  @override
  Object? root(String name) {
    Object? parse() {
      final c = vfs.resolve(name);
      return c == null
          ? null
          : MetaFile.parse(c.open(), MetaTypeRegistry.s1).root;
    }

    return name.toLowerCase().endsWith('.prop')
        ? _props.putIfAbsent(name.toLowerCase(), parse)
        : parse();
  }

  @override
  String? nameOf(int crc) => names.nameOf(crc);
}

void main() {
  final dir = gameDir('s1');
  late GameVfs vfs;
  late SliceGraph g;
  setUpAll(() {
    // Without an install the tests skip and this does nothing.
    if (dir == null) return;
    vfs = GameVfs.mount(GameInstall.open(dir, seasons: baseProfiles()));
    g = SliceWalk(_VfsInput(vfs)).walk('adv_forestTreehouse.scene');
  });
  tearDownAll(() {
    // Without an install the tests skip and this does nothing.
    if (dir == null) return;
    vfs.close();
  });

  Set<(String, String)> pairs() => {
    for (final b in g.animations)
      if (b.skeleton case final skl?)
        (b.animation.toLowerCase(), skl.toLowerCase()),
  };

  test('treehouse: agents, characters, skeletons', () {
    expect(g.agents, hasLength(287));
    final chars = g.agents.where((a) => a.kind == AgentKind.character);
    expect(chars, hasLength(45));
    expect({for (final a in chars) a.skeleton}, hasLength(14));
  }, skip: dir == null ? 'no s1 install' : false);

  test(
    'treehouse: unheld embedded chores, aliased voice lines and prop animations bind',
    () {
      final p = pairs();
      for (final (anm, skl) in [
        ('skm1_action_jessepunchesivor.anm', 'skm1_jesse.skl'),
        ('skm5_idle_reubensita.anm', 'skm5_reuben.skl'),
        ('skm0_squid_swim.anm', 'skm0_squid.skl'),
        ('skm1_move_minecraftgmwalkfast.anm', 'skm1_jesse.skl'),
      ]) {
        expect(p, contains((anm, skl)), reason: '$anm on $skl');
      }
      // Lines that reuse another line's recording (3670… clips) bind as lipsync.
      final aliased = (g.files['anm'] ?? const <String>{}).where(
        (a) => a.startsWith('3670'),
      );
      expect(aliased, isNotEmpty);
      for (final a in aliased) {
        expect(
          g.animations.any((b) => b.animation == a),
          isTrue,
          reason: '$a has no binding',
        );
      }
      for (final skl in [
        'skm0_chicken.skl',
        'skm0_squid.skl',
        'skm0_creeper.skl',
      ]) {
        expect(p.any((x) => x.$2 == skl), isTrue, reason: '$skl has no clips');
      }
      final noPlayer = g.unresolved.where((u) => u.reason == 'no player found');
      for (final u in noPlayer) {
        print('  no player: ${u.ref} <- ${u.from}');
      }
      print(
        'bindings ${g.animations.length}, distinct pairs ${p.length}, '
        'unresolved ${g.unresolved.length} (no player: ${noPlayer.length})',
      );
    },
    skip: dir == null ? 'no s1 install' : false,
  );
}
