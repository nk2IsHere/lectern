import 'dart:io';
import 'package:mcsm_paths/mcsm_paths.dart';

/// The converted treehouse slice (dev data on the external drive).
final slicePath =
    Platform.environment['MCSM_SLICE'] ??
    mcsmPath('converted/s1/slices/adv_forestTreehouse');

/// A `skip:` reason when the slice isn't mounted.
Object get sliceSkip => File('$slicePath/manifest.json').existsSync()
    ? false
    : 'no slice at $slicePath';
