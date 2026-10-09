import 'package:args/command_runner.dart';
import 'package:telltale/telltale.dart';

import '../util.dart';
import 'info_command.dart';

class CatCommand extends Command<int> {
  CatCommand(this.out, this.writeBytes) {
    argParser.addFlag(
      'decrypt-lua',
      help: 'Decrypt Telltale Lua before writing.',
    );
  }
  final StringSink out;
  final void Function(List<int>) writeBytes;
  @override
  final name = 'cat';
  @override
  final description = 'Write one file (winning copy) to stdout.';

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.length < 2) {
      throw UsageException('usage: mcsm cat <install-dir> <name>', usage);
    }
    final inst = GameInstall.open(installArg(this));
    final v = GameVfs.mount(inst, tolerant: true);
    warnFailed(v);
    try {
      final c = v.resolve(rest[1]);
      if (c == null) {
        out.writeln('not found: ${rest[1]}');
        return 1;
      }
      var data = c.open().read(0, c.entry.size);
      if (argResults!['decrypt-lua'] as bool &&
          sniff(data).startsWith('lua:')) {
        data = decodeLua(data, inst.cipher, source: c.name).bytes;
      }
      writeBytes(data);
      return 0;
    } finally {
      v.close();
    }
  }
}
