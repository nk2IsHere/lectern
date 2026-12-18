import 'dart:io' show Platform;

/// The worker settings of the particle stores of both games, read when a
/// store is made.
abstract final class ParticleWorkers {
  /// The worker isolates of each store's pool, 0 for none, which is the
  /// default unless `MCSM_BUILD_WORKERS` is set. A store's isolate runs its
  /// stages alone until its pool has started, with the same bytes.
  static int workers = _workersSet ?? 0;

  /// Runs on each worker's thread as it leaves its event loop, such as a
  /// raise of the thread's priority. A top-level or static function.
  static void Function()? onThread;

  /// The least live particles of a stage that runs on the workers, 2,048
  /// unless `MCSM_PARTICLES_PARALLEL` is set. A stage of fewer stays on the
  /// store's isolate, where its hand-off to the workers would cost more
  /// than the stage.
  static int parallelParticles = _parallelSet ?? 2048;

  /// The stages that the stores of this isolate ran on their workers.
  static int stages = 0;
}

final _workersSet = int.tryParse(
  Platform.environment['MCSM_BUILD_WORKERS'] ?? '',
);

final _parallelSet = int.tryParse(
  Platform.environment['MCSM_PARTICLES_PARALLEL'] ?? '',
);
