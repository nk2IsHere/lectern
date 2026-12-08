import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:mcsm_setup/mcsm_setup.dart' show ProcessJob;
import 'package:mcsm_tool/mcsm_tool.dart';
import 'package:telltale/telltale.dart';

Future<void> main(List<String> args) async {
  // The runs of this tool and the compilers that it starts end with it.
  ProcessJob.holdChildren();
  try {
    exitCode =
        await buildRunner(out: stdout, writeBytes: stdout.add).run(args) ?? 0;
  } on UsageException catch (e) {
    stderr.writeln(e);
    exitCode = 64;
  } on TelltaleFormatError catch (e) {
    stderr.writeln(e);
    exitCode = 65;
  } on ArgumentError catch (e) {
    stderr.writeln(e.message);
    exitCode = 64;
  }
  await stdout.flush();
}
