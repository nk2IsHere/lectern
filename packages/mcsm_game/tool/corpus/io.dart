import 'dart:io';

export 'package:prismarine_replay/corpus.dart'
    show GzWriter, LineReader, glob, opt, readRoute;

final toolDir = File.fromUri(Platform.script).parent.path;
