import 'dart:io';
import 'package:mcsm_paths/mcsm_paths.dart';

/// The converted treehouse slice: `$MCSM_SLICE`, or its place on the drive.
final slicePath =
    Platform.environment['MCSM_SLICE'] ??
    mcsmPath('converted/s1/slices/adv_forestTreehouse');

/// The skip reason when the slice isn't on this machine.
Object get sliceSkip => File('$slicePath/manifest.json').existsSync()
    ? false
    : 'no slice at $slicePath';
