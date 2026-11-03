part of 'slice_job.dart';

extension _SliceClips on SliceRun {
  void _clips() {
    // Clips: each distinct (animation, skeleton); a skeleton-less agent's
    // clip is a prop clip, its sidecar only, at animations/_props/
    // (REPORT-attachments §7.1).
    const props = '_props';
    // Animations the Lua plays by name (PlayAnimation: QuickTimeEvent_UI's
    // skeleton-less arrows) convert as prop clips (plan 4d-2).
    final animations = [
      ...g.animations,
      for (final a in luaProps.where((n) => n.toLowerCase().endsWith('.anm')))
        if (!g.animations.any(
          (b) =>
              b.skeleton == null &&
              b.animation.toLowerCase() == a.toLowerCase(),
        ))
          AnimBinding(a, null, '', 'lua:$a'),
    ];
    final via = <(String, String), List<String>>{};
    for (final b in animations) {
      (via[(b.animation.toLowerCase(), b.skeleton?.toLowerCase() ?? props)] ??=
              [])
          .add(b.via);
    }
    final firstOf = {
      for (final b in animations)
        (b.animation.toLowerCase(), b.skeleton?.toLowerCase() ?? props): b,
    };
    for (final MapEntry(key: k, value: b) in firstOf.entries) {
      final stem = safeFileName(_stem(b.animation));
      final skl = b.skeleton;
      if (skl == null) {
        asset(b.animation, 'animation', () {
          final sidecar = convertPropAnimationS1(
            AnimationS1.fromMeta(need(b.animation)),
            name: _stem(b.animation),
            names: syms,
          );
          write('animations/$props/$stem.json', utf8.encode(jsonText(sidecar)));
          return ['animations/$props/$stem.json'];
        }, extra: {'skeleton': null, 'via': via[k]});
        continue;
      }
      final sklStem = safeFileName(_stem(skl));
      asset(b.animation, 'animation', () {
        final c = convertAnimationS1(
          AnimationS1.fromMeta(need(b.animation)),
          skeleton: skeleton(skl),
          name: _stem(b.animation),
          skeletonName: skl,
          names: syms,
        );
        checkGlb(c.glb);
        write('animations/$sklStem/$stem.glb', c.glb);
        write(
          'animations/$sklStem/$stem.json',
          utf8.encode(jsonText(c.sidecar)),
        );
        return [
          'animations/$sklStem/$stem.glb',
          'animations/$sklStem/$stem.json',
        ];
      }, extra: {'skeleton': skl, 'via': via[k]});
    }
  }
}
