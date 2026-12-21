import 'dart:isolate';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart';

/// Decodes the header of glb [bytes] ([MeshStreams.headerOf]) on a worker of
/// [pool]. Throws a FormatException at once for bytes that are not a glb.
Future<Map<String, Object?>> meshHeaderOn(JobPool pool, Uint8List bytes) =>
    pool.run(
      _decode(TransferableTypedData.fromList([MeshStreams.headOf(bytes)])),
      label: 'mesh head',
    );

// The job's closure is sent to the worker and must capture the head alone.
Map<String, Object?> Function() _decode(TransferableTypedData head) =>
    () => MeshStreams.headerOf(head.materialize().asUint8List());
