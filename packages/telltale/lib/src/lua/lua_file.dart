import 'dart:typed_data';

import '../crypto/blowfish.dart';
import '../errors.dart';

enum LuaEncryption { none, len, leo }

enum LuaForm { source, bytecode }

/// Header of every in-archive MCSM script after decryption: Lua 5.2, format 0,
/// little-endian, int/size_t/Instruction 4 bytes, lua_Number a 4-byte float
/// (docs/formats/lua-and-resdesc.md).
const lua52Header = [
  0x1B, 0x4C, 0x75, 0x61, 0x52, 0x00, 0x01, 0x04, 0x04, //
  0x04, 0x04, 0x00, 0x19, 0x93, 0x0D, 0x0A, 0x1A, 0x0A,
];

class DecodedLua {
  const DecodedLua(this.bytes, this.form, this.encryption);
  final Uint8List bytes;
  final LuaForm form;
  final LuaEncryption encryption;
}

bool _startsWith(Uint8List b, List<int> p) {
  if (b.length < p.length) return false;
  for (var i = 0; i < p.length; i++) {
    if (b[i] != p[i]) return false;
  }
  return true;
}

const _sigLua = [0x1B, 0x4C, 0x75, 0x61];
const _sigLEn = [0x1B, 0x4C, 0x45, 0x6E];
const _sigLEo = [0x1B, 0x4C, 0x45, 0x6F];

/// Decrypts Telltale Lua (`\x1bLEn` / `\x1bLEo`) or passes plain chunks/source through.
DecodedLua decodeLua(Uint8List file, Blowfish cipher, {String source = '?'}) {
  if (_startsWith(file, _sigLEn)) {
    final out = Uint8List(file.length)
      ..setAll(0, _sigLua)
      ..setAll(4, cipher.decrypt(Uint8List.sublistView(file, 4)));
    if (out.length < 5 || out[4] != 0x52) {
      throw TelltaleFormatError(
        'LEn script did not decrypt to Lua 5.2 bytecode (wrong key?)',
        source: source,
        offset: 0,
      );
    }
    return DecodedLua(out, LuaForm.bytecode, LuaEncryption.len);
  }
  if (_startsWith(file, _sigLEo)) {
    return _classify(
      cipher.decrypt(Uint8List.sublistView(file, 4)),
      LuaEncryption.leo,
      source,
    );
  }
  return _classify(file, LuaEncryption.none, source);
}

DecodedLua _classify(Uint8List bytes, LuaEncryption enc, String source) {
  if (_startsWith(bytes, _sigLua)) {
    return DecodedLua(bytes, LuaForm.bytecode, enc);
  }
  final n = bytes.length < 4096 ? bytes.length : 4096;
  for (var i = 0; i < n; i++) {
    final c = bytes[i];
    if (c < 0x20 && c != 0x09 && c != 0x0A && c != 0x0D) {
      throw TelltaleFormatError(
        'Lua decoded to neither bytecode nor text (byte 0x${c.toRadixString(16)} at $i)',
        source: source,
        offset: i,
      );
    }
  }
  return DecodedLua(bytes, LuaForm.source, enc);
}
