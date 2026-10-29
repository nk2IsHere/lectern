/// The runtime API over mcsm_chore that the D1 driver (and later SP4) drives:
/// scene view, per-agent properties, chore handles, idle slots, a cooperative
/// scheduler on runtime time, and the event log
/// (research/2026-10-10/sp3/REPORT-scenario.md "Runtime API").
library;

export 'package:mcsm_chore/mcsm_chore.dart';

export 'src/camera_director.dart';
export 'src/chore_handle.dart';
export 'src/event_log.dart';
export 'src/idle_slots.dart';
export 'src/property_store.dart';
export 'src/property_view.dart';
export 'src/runtime.dart';
export 'src/scheduler.dart';
export 'src/world.dart';
export 'src/snapshot.dart';
