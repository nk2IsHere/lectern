import 'dart:io';

/// The converted treehouse slice: `$MCSM_SLICE`, or its place on the drive.
final slicePath =
    Platform.environment['MCSM_SLICE'] ??
    '/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse';

/// The skip reason when the slice isn't on this machine.
Object get sliceSkip => File('$slicePath/manifest.json').existsSync()
    ? false
    : 'no slice at $slicePath';
