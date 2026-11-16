// Resource and file-name bindings.
import 'package:mcsm_lua/mcsm_lua.dart';

import '../lua/objects.dart';
import '../session/session.dart';

/// `String_SetExtension`: [ext] without a leading '.' replaces
/// everything after the last '.', or is appended.
String setExtension(String name, String ext) {
  final e = ext.startsWith('.') ? ext.substring(1) : ext;
  final dot = name.lastIndexOf('.');
  return '${dot < 0 ? name : name.substring(0, dot)}.$e';
}

/// `Create`, `Load`, `Save`, `ResourceExists`, `FileStripExtension`,
/// `FileSetExtension`.
// alloc-setup: binds once; its closures are what the scripts call.
void bindResourceApi(LuaContext ctx) {
  final s = ctx.session;
  final b = ctx.api.bind;

  /// A resource argument's file name: a handle's, a string as given, a
  /// Symbol by CRC.
  String? fileOf(Object? v) {
    final h = ctx.objects.handleOf(v);
    if (h != null) return h.file ?? s.fileOfCrc(h.crc);
    if (ctx.objects.symbols.isSymbol(v)) {
      return s.fileOfCrc(ctx.objects.symbols.luaToSymbol(v));
    }
    if (v is String) return v;
    if (v is double) return numberToString(v, ctx.vm.profile);
    return null;
  }

  // An existing or unnamed resource only sets the console channel to
  // "ScriptError" and prints nothing; the result is false, with no script
  // error (see formats/telltale/engine-api/saves.md, "Script helpers").
  b('Create', (L) {
    final path = L.toStr(1);
    L.setTop(0);
    final ok = path != null && s.createResource(path);
    L.push(ok);
    return 1;
  });
  b('Load', (L) {
    final f = fileOf(L.arg(1));
    L.setTop(0);
    final name = f == null ? null : s.resourceName(f);
    L.push(
      name == null
          ? null
          : ctx.objects.handleTable(
              ctx.objects.handleRef(symbolOfLua(name), name),
            ),
    );
    return 1;
  });
  b('Save', (L) {
    // Writes the resource to the user store when there is one on disk
    // (save/load spec R1); the result is whether it exists.
    final f = fileOf(L.arg(1));
    L.setTop(0);
    final name = f == null ? null : s.resourceName(f);
    if (name != null) s.store?.save(s, name);
    L.push(name != null);
    return 1;
  });
  b('ResourceExists', (L) {
    final v = L.arg(1);
    if (v is LuaTable) {
      L.push(ctx.objects.cache.objectOf(v) != null);
    } else {
      final f = fileOf(v);
      L.push(f != null && s.resourceName(f) != null);
    }
    return 1;
  });
  b('FileStripExtension', (L) {
    final name = L.toStr(1) ?? '';
    final dot = name.lastIndexOf('.');
    L.push(dot < 0 ? name : name.substring(0, dot));
    return 1;
  });
  b('FileSetExtension', (L) {
    L.push(setExtension(L.toStr(1) ?? '', L.toStr(2) ?? ''));
    return 1;
  });
}
