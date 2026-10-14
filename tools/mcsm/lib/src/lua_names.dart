import 'package:telltale/telltale.dart';

/// Every string constant (main function and nested protos) of the winning
/// `.lua` chunks in [vfs], decrypted with [cipher]: names for the Symbols the
/// records leave as bare CRCs (dialog node names, property keys). Source-form
/// or unreadable files are skipped.
Iterable<String> luaStringConstants(GameVfs vfs, Blowfish cipher) =>
    luaScripts(vfs, cipher).expand((s) => s.strings);

/// One script's global functions and string constants.
class LuaScriptNames {
  LuaScriptNames(this.script, this.functions, this.strings);
  final String script;

  /// [luaGlobalFunctions] of its main chunk.
  final Set<String> functions;

  /// Every string constant, main function and nested protos, in order.
  final List<String> strings;
}

/// [LuaScriptNames] of each winning bytecode `.lua` chunk in [vfs]
/// (decrypted with [cipher]); source-form or unreadable files are skipped.
Iterable<LuaScriptNames> luaScripts(GameVfs vfs, Blowfish cipher) sync* {
  for (final copies in vfs.allCopies()) {
    final c = copies.first;
    if (!c.name.toLowerCase().endsWith('.lua')) continue;
    final LuaChunk chunk;
    try {
      final d = decodeLua(
        c.open().read(0, c.entry.size),
        cipher,
        source: c.name,
      );
      if (d.form != LuaForm.bytecode) continue;
      chunk = LuaChunk.parse(d.bytes, source: c.name);
    } on TelltaleFormatError {
      continue;
    }
    yield LuaScriptNames(
      c.name,
      luaGlobalFunctions(chunk.main),
      _strings(chunk.main).toList(),
    );
  }
}

Iterable<String> _strings(LuaProto p) sync* {
  for (final k in p.constants) {
    if (k is String) yield k;
  }
  for (final q in p.protos) {
    yield* _strings(q);
  }
}

/// The global functions [main] defines: `Name = function … end` (and
/// `function Name() … end`) at the chunk's top level, which Lua 5.2
/// compiles to `CLOSURE r, p` then `SETTABUP _ENV K("Name") r`.
Set<String> luaGlobalFunctions(LuaProto main) {
  const closure = 37, setTabUp = 8;
  final out = <String>{};
  for (var i = 1; i < main.code.length; i++) {
    final ins = main.code[i], prev = main.code[i - 1];
    if (ins & 0x3f != setTabUp || prev & 0x3f != closure) continue;
    final b = ins >> 23 & 0x1ff, c = ins >> 14 & 0x1ff;
    // The value is the register the closure was made in; the key a constant.
    if (c != (prev >> 6 & 0xff) || b < 256) continue;
    final k = b - 256;
    if (k >= main.constants.length) continue;
    if (main.constants[k] case final String n) out.add(n);
  }
  return out;
}

/// Prop callbacks (CombatZombieAI.lua: the zombie's "Combat Enemy - Hit
/// Function" = "ZombieHit"): each global function of [scripts] → the chores
/// its script names (a constant ending `.chore`, or a bare one with `.chore`
/// appended), when [exists]. Scripts naming no chore add nothing.
Map<String, Set<String>> luaCallbackChores(
  Iterable<LuaScriptNames> scripts,
  bool Function(String) exists,
) {
  final out = <String, Set<String>>{};
  for (final s in scripts) {
    final chores = {
      for (final k in s.strings)
        for (final n in [
          if (k.toLowerCase().endsWith('.chore')) k,
          if (!k.contains('.')) '$k.chore',
        ])
          if (exists(n)) n,
    };
    if (chores.isEmpty) continue;
    for (final f in s.functions) {
      (out[f] ??= {}).addAll(chores);
    }
  }
  return out;
}
