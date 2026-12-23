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

/// Runs [last] and ends the player when its window closes on Linux, whose
/// runner asks for it here instead of destroying the window.
void onWindowClosed(void Function() last) {
  if (!Platform.isLinux) return;
  const MethodChannel('mcsm/quit').setMethodCallHandler((_) async {
    try {
      last();
    } finally {
      quitPlayer(0);
    }
  });
}
