import 'dart:io';
import 'package:mcsm_paths/mcsm_paths.dart';

/// The converted treehouse slice (dev data on the external drive).
final slicePath =
    Platform.environment['MCSM_SLICE'] ??
    convertedSlice('adv_forestTreehouse', season: 's1');

/// A `skip:` reason when the slice isn't mounted.
Object get sliceSkip => (overlayGameFile(slicePath, 'manifest.json') != null)
    ? false
    : 'no slice at $slicePath';
