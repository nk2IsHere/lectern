// mcsm patch (third_party/flutter_scene/PATCHES.md, P1): draw-order keys that
// are the same from run to run.
//
// 0.24.3 sorts draws by `identityHashCode` of their pipeline, material and
// geometry, so surfaces at equal depth drew in a different order in every run
// and captures differed in a few pixels. These keys number each object the
// first time a sort asks for it; the objects are first asked for in the order
// the scene creates and mounts them, so the order is the same in every run
// that loads the same scene the same way.

import 'package:flutter_scene/src/render/pipeline_warm.dart';

/// The key of [object]: 1, 2, 3… in the order of first use.
///
/// A warm-up frame (P6) numbers nothing: an object it is first to sort gets
/// a scratch key, so the shown frames' keys are those of a run without it.
int drawOrderKeyOf(Object object) => PipelineWarm.active
    ? _keys[object] ?? (_warmKeys[object] ??= ++_warmLast)
    : _keys[object] ??= ++_last;

var _last = 0;
final _keys = Expando<int>('draw-order key');
var _warmLast = 1 << 40;
final _warmKeys = Expando<int>('warm-up draw-order key');
