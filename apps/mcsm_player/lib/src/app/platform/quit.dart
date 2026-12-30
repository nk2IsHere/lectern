// The end of the player's process.
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/services.dart' show MethodChannel;

/// Ends the player with [code] once its own work is done.
///
/// On Linux the process ends without the exit handlers of the C library.
/// They free what the raster thread and the workers of Dart still use, and
/// a run then ends in a segmentation fault now and then. The kernel frees all
/// of it anyway.
Never quitPlayer(int code) {
  if (Platform.isLinux) {
    final c = DynamicLibrary.process();
    // What the log still holds in the C library's buffers.
    c.lookupFunction<
      Int32 Function(Pointer<Void>),
      int Function(Pointer<Void>)
    >('fflush')(nullptr);
    c.lookupFunction<Void Function(Int32), void Function(int)>('_exit')(code);
  }
  exit(code);
}

/// Runs [last] when the runner says that the player is to end. On Linux the
/// window closes and on Windows its session ends at a logout or a shutdown, and
/// the player ends here. On macOS the system asks the player to quit, as for a
/// closed window, Cmd+Q or a logout, and the runner ends it after the answer.
void onWindowClosed(void Function() last) {
  const MethodChannel('mcsm/quit').setMethodCallHandler((_) async {
    try {
      last();
    } finally {
      if (!Platform.isMacOS) quitPlayer(0);
    }
    return null;
  });
}
