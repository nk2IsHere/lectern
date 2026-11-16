// Idle slot defaults.
import 'package:mcsm_runtime/mcsm_runtime.dart';

import '../session/session.dart';

/// A preferences `IdleSlotDefaults` value, by `mIdleSlot`.
final class IdleSlotRef {
  const IdleSlotRef(this.slot);
  final int slot;
}

/// "Idle Defaults: Background Slot" is slot 1, "Idle Defaults: Idle Slot N"
/// slot N + 1; other names have no value.
int? idleSlotOfName(String name) {
  if (name == 'Idle Defaults: Background Slot') return 1;
  final m = RegExp(r'^Idle Defaults: Idle Slot (\d+)$').firstMatch(name);
  final n = m == null ? null : int.parse(m[1]!);
  return n != null && n >= 1 && n <= 10 ? n + 1 : null;
}

/// `IdleGetSlotDefaults` (a table aliasing the value in place),
/// `IdleSetSlotDefaultsTransitionStyle`, `IdleSetSlotDefaultsBasePriority`.
// alloc-setup: binds once; its closures are what the scripts call.
void bindIdleApi(LuaContext ctx) {
  final idle = ctx.session.runtime.idle;
  final b = ctx.api.bind;
  final refs = ctx.idleSlotRefs;

  int? slotOf(Object? v) => switch (ctx.objects.cache.objectOf(v)) {
    IdleSlotRef(:final slot) => slot,
    _ => null,
  };

  b('IdleGetSlotDefaults', (L) {
    final slot = idleSlotOfName(L.toStr(1) ?? '');
    L.push(
      slot == null
          ? null
          : ctx.objects.cache.push(
              refs.putIfAbsent(slot, () => IdleSlotRef(slot)),
              meta: ctx.objects.scriptObjectMeta,
            ),
    );
    return 1;
  });
  b('IdleSetSlotDefaultsTransitionStyle', (L) {
    final slot = slotOf(L.arg(1));
    final which = L.toStr(2);
    final style = const {
      'immediate': IdleStyle.immediate,
      'linear': IdleStyle.linear,
      'ease': IdleStyle.ease,
    }[L.toStr(3)];
    if (slot == null || style == null) return 0;
    final d = idle.defaults[slot] ?? const IdleSlotDefaults();
    idle.defaults[slot] = switch (which) {
      'in' => d.copyWith(inStyle: style),
      'transition' => d.copyWith(transitionStyle: style),
      'out' => d.copyWith(outStyle: style),
      _ => d,
    };
    return 0;
  });
  b('IdleSetSlotDefaultsBasePriority', (L) {
    final slot = slotOf(L.arg(1));
    final n = L.toNumber(2);
    if (slot == null || n == null) return 0;
    final d = idle.defaults[slot] ?? const IdleSlotDefaults();
    idle.defaults[slot] = d.copyWith(basePriority: n.truncate());
    return 0;
  });
}
