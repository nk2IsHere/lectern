// Ported from Lua 5.2.3 ldebug.c, lobject.c (luaO_chunkid) and lauxlib.c
// (luaL_argerror, luaL_traceback) (MIT; see LICENSE-lua).

import 'state.dart';
import 'value.dart';

/// "No location" for an operand in error messages (a constant or temporary).
const noLoc = -1 << 40;

const _idSize = 60;

/// `luaO_chunkid` with `LUA_IDSIZE` 60.
String chunkId(String source) {
  const rets = '...';
  if (source.startsWith('=')) {
    final s = source.substring(1);
    return s.length <= _idSize - 1 ? s : s.substring(0, _idSize - 1);
  }
  if (source.startsWith('@')) {
    final s = source.substring(1);
    if (s.length <= _idSize - 1) return s;
    final keep = _idSize - 1 - rets.length;
    return rets + s.substring(s.length - keep);
  }
  const pre = '[string "', pos = '"]';
  final avail = _idSize - (pre.length + rets.length + pos.length) - 1;
  final nl = source.indexOf('\n');
  if (source.length < avail && nl < 0) return '$pre$source$pos';
  var l = nl >= 0 ? nl : source.length;
  if (l > avail) l = avail;
  return '$pre${source.substring(0, l)}$rets$pos';
}

/// The variable description for an operand at [loc] (`varinfo`): register
/// index ≥ 0, `~upvalue` index, or [noLoc].
String varInfo(LuaThread L, int loc) => '';

/// `luaG_typeerror`.
Never typeError(LuaThread L, Object? o, String op, int loc) =>
    L.runError('attempt to $op a ${luaTypeName(o)} value${varInfo(L, loc)}');

/// `luaG_ordererror`.
Never orderError(LuaThread L, Object? p1, Object? p2) {
  final t1 = luaTypeName(p1), t2 = luaTypeName(p2);
  if (t1 == t2) L.runError('attempt to compare two $t1 values');
  L.runError('attempt to compare $t1 with $t2');
}

/// `luaL_argerror`.
Never argErrorImpl(LuaThread L, int narg, String extramsg) =>
    L.throwError("${L.where(1)}bad argument #$narg to '?' ($extramsg)");

/// `luaL_traceback` of [L] from [level], after [msg].
String traceback(LuaThread L, String? msg, int level) {
  final sb = StringBuffer();
  if (msg != null) sb.writeln(msg);
  sb.write('stack traceback:');
  for (var lv = level; ; lv++) {
    final c = L.callInfoAt(lv);
    if (c == null) break;
    if (c.isLua) {
      final p = c.cl!.p;
      sb.write('\n\t${chunkId(p.source ?? '?')}:${p.lineAt(c.savedPc - 1)}: in ');
      sb.write(p.lineDefined == 0
          ? 'main chunk'
          : "function <${chunkId(p.source ?? '?')}:${p.lineDefined}>");
    } else {
      sb.write('\n\t[C]: in ?');
    }
  }
  return sb.toString();
}
