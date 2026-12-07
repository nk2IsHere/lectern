part of 'slice_job.dart';

extension _SliceClips on SliceRun {
  Future<void> _clips() async {
    // Clips: each distinct (animation, skeleton); a skeleton-less agent's
    // clip is a prop clip, its sidecar only, at animations/_props/ (see
    // formats/port/slice.md "Clips").
    const props = '_props';
    // Animations the Lua plays by name (PlayAnimation: QuickTimeEvent_UI's
    // skeleton-less arrows) convert as prop clips.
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
    final clips = firstOf.entries.toList();
    await pooledAssets(
      clips.length,
      source: (i) => clips[i].value.animation,
      kind: 'animation',
      job: (i) {
        final b = clips[i].value;
        final skl = b.skeleton;
        if (skl == null) return PoolJob('propClip', const [], b.animation);
        // The slice's skeletons, which the scenes' joints come from. A
        // skeleton that does not read fails the clip on the worker, after
        // the animation's own errors.
        try {
          skeleton(skl);
        } on TelltaleFormatError {
          // The worker reports it.
        }
        return PoolJob('clip', const [], (b.animation, skl));
      },
      extra: (i) => {
        'skeleton': clips[i].value.skeleton,
        'via': via[clips[i].key],
      },
    );
  }
}
