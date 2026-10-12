// Lists a script's functions (line defined, last line) with their string
// constants: `dart run tool/protos.dart <file.luac> [line]`.
import 'dart:io';

import 'package:mcsm_lua/mcsm_lua.dart';

void main(List<String> args) {
  final vm = LuaVm(profile: LuaProfile.gameApp);
  final fn = vm.load(File(args[0]).readAsBytesSync(), args[0]);
  final want = args.length > 1 ? int.parse(args[1]) : null;
  void walk(LuaProto p) {
    if (want == null || (p.lineDefined <= want && want <= p.lastLineDefined)) {
      final strings = [
        for (final c in p.constants)
          if (c is String) c,
      ];
      print('${p.lineDefined}-${p.lastLineDefined}: ${strings.join(' | ')}');
    }
    p.protos.forEach(walk);
  }

  walk(fn.p);
}
