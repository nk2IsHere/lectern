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

  /// The least live particles of a stage that runs on the workers. A stage
  /// of fewer stays on the store's isolate, where its hand-off to the
  /// workers would cost more than the stage.
  static int parallelParticles = 2048;
}

final _workersSet = int.tryParse(
  Platform.environment['MCSM_BUILD_WORKERS'] ?? '',
);
