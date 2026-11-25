import 'dart:io';
import 'package:mcsm_paths/mcsm_paths.dart';

/// The converted treehouse slice: `$MCSM_SLICE`, or its place on the drive.
final slicePath =
    Platform.environment['MCSM_SLICE'] ??
    convertedSlice('adv_forestTreehouse', season: 's1');
