// A frame plan's draws counted per pass by kind, for the renderer merge's
// census (the one-builder spec, step M1): what each builder's frame holds,
// side by side for both seasons.
import 'package:prismarine_frame/prismarine_frame.dart';

/// [plan]'s passes, one line each: the pass, its draws (rows among them) and
/// those draws by kind: mesh (skinned, blended, indirect among them), inline
/// geometry, screen quads; then the frame's totals. Compute passes count
/// their dispatches. Draws that skin in their vertex stage (S1's, a
/// `JointInfo` block) count as `joints` with their indices, and the last
/// line says how many such batches the frame has and how often it draws
/// them, for what one skinning dispatch a frame would spare.
String drawCensus(FramePlan plan) {
  final b = StringBuffer();
  final total = <String, int>{};
  final jointBatches = <String, int>{};
  void add(Map<String, int> m, String k, [int n = 1]) =>
      m.update(k, (v) => v + n, ifAbsent: () => n);
  for (final p in plan.passes) {
    final c = <String, int>{};
    if (p is RenderPassPlan) {
      final rows = p.rows?.plans.length ?? 0;
      add(c, 'draws', p.allDraws.length);
      if (rows > 0) add(c, 'rows', rows);
      for (final d in p.allDraws) {
        switch (d.geometry) {
          case DrawMeshGeometry(
            :final mesh,
            :final firstIndex,
            :final indexCount,
            :final streams,
            :final indirect,
          ):
            add(c, 'mesh');
            if (d.vertexResources.blocks.containsKey('JointInfo')) {
              add(c, 'joints');
              add(c, 'joint indices', indexCount);
              add(jointBatches, '$mesh|$firstIndex|$indexCount');
            }
            if (streams.isNotEmpty) add(c, 'skinned');
            if (indirect != null) add(c, 'indirect');
            if (d.state.blends.any((x) => x.enabled)) add(c, 'blended');
          case InlineGeometry():
            add(c, 'inline');
          case ScreenGeometry():
            add(c, 'screen');
        }
      }
    } else {
      add(c, 'compute');
    }
    c.forEach((k, v) => add(total, k, v));
    b.writeln(
      '  ${p.name}: ${[for (final MapEntry(:key, :value) in c.entries) '$key $value'].join(', ')}',
    );
  }
  if (jointBatches.isNotEmpty) {
    final draws = jointBatches.values.fold(0, (a, n) => a + n);
    b.writeln(
      '  skinned in the vertex stage: ${jointBatches.length} batches drawn '
      '$draws times',
    );
  }
  b.write(
    '  all ${plan.passes.length} passes: '
    '${[for (final MapEntry(:key, :value) in total.entries) '$key $value'].join(', ')}',
  );
  return b.toString();
}
