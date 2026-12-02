import 'dart:io';
import 'package:mcsm_paths/mcsm_paths.dart';

/// The converted treehouse slice: `$MCSM_SLICE`, or its place on the drive.
final slicePath =
    Platform.environment['MCSM_SLICE'] ??
    convertedSlice('adv_forestTreehouse', season: 's1');

/// The skip reason when the slice isn't on this machine.
Object get sliceSkip => (overlayGameFile(slicePath, 'manifest.json') != null)
    ? false
    : 'no slice at $slicePath';
