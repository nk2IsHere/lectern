// The `math.random` of the reference build's profile (LuaProfile.stock).

import '../number.dart';
import '../state.dart';
import '../value.dart';

/// The oracle's `math.random` uses libc `rand()`, which can't be matched;
/// this stand-in is a Park–Miller generator (a ruling; tests avoid it).
int _randSeed = 1;

/// The stock `math.random` generator's state (snapshots).
int get luaStockRandSeed => _randSeed;
set luaStockRandSeed(int v) => _randSeed = v;
int _rand() {
  _randSeed = (_randSeed * 16807) % 2147483647;
  return _randSeed;
}

const _randMax = 2147483647;

int randomStock(LuaThread L) {
  final r = f32((_rand() % _randMax) / _randMax);
  switch (L.getTop()) {
    case 0:
      L.push(r);
    case 1:
      final u = L.checkNumber(1);
      if (!(1.0 <= u)) L.argError(1, 'interval is empty');
      L.push(f32(f32(r * u).floorToDouble() + 1.0));
    case 2:
      final l = L.checkNumber(1);
      final u = L.checkNumber(2);
      if (!(l <= u)) L.argError(2, 'interval is empty');
      L.push(f32(f32(r * f32(f32(u - l) + 1)).floorToDouble() + l));
    default:
      L.luaError('wrong number of arguments');
  }
  return 1;
}

int randomseedStock(LuaThread L) {
  _randSeed = L.checkUnsigned(1) % 2147483647;
  if (_randSeed == 0) _randSeed = 1;
  _rand();
  return 0;
}

/// The Lua runtime's process-wide counters a snapshot carries: the next
/// object id and the stock `math.random` seed.
(int, int) luaSnapCounters() => (luaNextId, luaStockRandSeed);

void luaRestoreCounters((int, int) c) {
  luaNextId = c.$1;
  luaStockRandSeed = c.$2;
}
