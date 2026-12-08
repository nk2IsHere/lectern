import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

/// Sends each line of the standard input to the first of [args] and null
/// once it closes. With the second of [args] it ends the process then.
/// Runs on an isolate of its own, as a tool's long synchronous steps would
/// hold back a listener on the main one.
void readStdin((SendPort, bool) args) {
  final (to, stop) = args;
  stdin
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen(
        to.send,
        onDone: () {
          if (stop) exit(1);
          to.send(null);
        },
      );
}
