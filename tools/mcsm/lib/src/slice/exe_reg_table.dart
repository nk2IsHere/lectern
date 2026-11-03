import 'dart:typed_data';

/// The Lua C functions GameApp.exe (32-bit) registers by static initialiser:
/// `push <name>; push <fn>; push eax; mov ecx, <obj>; call <register>`
/// (`68 n32 68 f32 50 B9 o32 E8 r32`). The register function is the call
/// target most of these sites share. [text] is the code section loaded at
/// [textVa]; [cstr] reads a C string at a VA. Names come back sorted, once.
List<String> scanRegistrations(
  Uint8List text,
  int textVa,
  String? Function(int va) cstr,
) {
  int u32(int o) =>
      text[o] | (text[o + 1] << 8) | (text[o + 2] << 16) | (text[o + 3] << 24);
  final byTarget = <int, List<int>>{};
  for (var o = 0; o + 21 <= text.length; o++) {
    if (text[o] != 0x68 ||
        text[o + 5] != 0x68 ||
        text[o + 10] != 0x50 ||
        text[o + 11] != 0xB9 ||
        text[o + 16] != 0xE8) {
      continue;
    }
    final rel = u32(o + 17).toSigned(32);
    final target = textVa + o + 21 + rel;
    (byTarget[target] ??= []).add(u32(o + 1));
  }
  if (byTarget.isEmpty) return const [];
  final best = byTarget.entries.reduce(
    (a, b) => a.value.length >= b.value.length ? a : b,
  );
  return {for (final va in best.value) ?cstr(va)}.toList()..sort();
}

/// The same for Minecraft2.exe (x64), whose static initialisers tail-call
/// the register function: `mov rdx, [rip+o]; lea r9, [rip+name];
/// lea r8, [rip+fn]; lea rcx, [rip+rec]; jmp <register>`
/// (`48 8B 15 d32 4C 8D 0D d32 4C 8D 05 d32 48 8D 0D d32 E9 r32`), see
/// formats/s2/lua.md "Engine bindings".
List<String> scanRegistrationsX64(
  Uint8List text,
  int textVa,
  String? Function(int va) cstr,
) {
  int s32(int o) =>
      (text[o] | (text[o + 1] << 8) | (text[o + 2] << 16) | (text[o + 3] << 24))
          .toSigned(32);
  bool at(int o, int a, int b, int c) =>
      text[o] == a && text[o + 1] == b && text[o + 2] == c;
  final byTarget = <int, List<int>>{};
  for (var o = 0; o + 33 <= text.length; o++) {
    if (!at(o, 0x48, 0x8B, 0x15) ||
        !at(o + 7, 0x4C, 0x8D, 0x0D) ||
        !at(o + 14, 0x4C, 0x8D, 0x05) ||
        !at(o + 21, 0x48, 0x8D, 0x0D) ||
        text[o + 28] != 0xE9) {
      continue;
    }
    final name = textVa + o + 14 + s32(o + 10);
    final target = textVa + o + 33 + s32(o + 29);
    (byTarget[target] ??= []).add(name);
  }
  if (byTarget.isEmpty) return const [];
  final best = byTarget.entries.reduce(
    (a, b) => a.value.length >= b.value.length ? a : b,
  );
  return {for (final va in best.value) ?cstr(va)}.toList()..sort();
}

/// [scanRegistrations] (PE32) or [scanRegistrationsX64] (PE32+) over a PE
/// image's `.text`, reading strings from any section.
List<String> engineApiNames(Uint8List exe) {
  if (exe.length < 0x40 || exe[0] != 0x4D || exe[1] != 0x5A) return const [];
  final bd = ByteData.sublistView(exe);
  final pe = bd.getUint32(0x3c, Endian.little);
  if (pe + 24 > exe.length) return const [];
  final nSections = bd.getUint16(pe + 6, Endian.little);
  final optSize = bd.getUint16(pe + 20, Endian.little);
  // The optional header's magic: 0x20b is PE32+, whose image base is 8
  // bytes at offset 24.
  final x64 = bd.getUint16(pe + 24, Endian.little) == 0x20b;
  final imageBase = x64
      ? bd.getUint64(pe + 24 + 24, Endian.little)
      : bd.getUint32(pe + 24 + 28, Endian.little);
  final sections = <(int va, int size, int raw)>[];
  Uint8List? text;
  var textVa = 0;
  for (var i = 0; i < nSections; i++) {
    final h = pe + 24 + optSize + i * 40;
    final name = String.fromCharCodes(
      exe.sublist(h, h + 8).takeWhile((c) => c != 0),
    );
    final vsize = bd.getUint32(h + 8, Endian.little);
    final va = imageBase + bd.getUint32(h + 12, Endian.little);
    final rawSize = bd.getUint32(h + 16, Endian.little);
    final raw = bd.getUint32(h + 20, Endian.little);
    sections.add((va, vsize > rawSize ? rawSize : vsize, raw));
    if (name == '.text') {
      text = Uint8List.sublistView(exe, raw, raw + rawSize);
      textVa = va;
    }
  }
  if (text == null) return const [];
  String? cstr(int va) {
    for (final (sva, size, raw) in sections) {
      if (va < sva || va >= sva + size) continue;
      var o = raw + (va - sva);
      final start = o;
      while (o < exe.length && exe[o] != 0 && o - start < 120) {
        final c = exe[o];
        if (c <= 32 || c >= 127) return null;
        o++;
      }
      return o == start ? null : String.fromCharCodes(exe.sublist(start, o));
    }
    return null;
  }

  return x64
      ? scanRegistrationsX64(text, textVa, cstr)
      : scanRegistrations(text, textVa, cstr);
}
