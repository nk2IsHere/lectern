/// The runtime API over mcsm_chore that the D1 driver (and later SP4) drives:
/// scene view, per-agent properties, chore handles, idle slots, a cooperative
/// scheduler on runtime time, and the event log
/// (research/2026-10-10/sp3/REPORT-scenario.md "Runtime API").
library;

export 'package:mcsm_chore/mcsm_chore.dart';

export 'src/core/chore_handle.dart';
export 'src/core/event_log.dart';
export 'src/core/idle_slots.dart';
export 'src/core/runtime.dart';
export 'src/core/scheduler.dart';
export 'src/core/snapshot.dart';
export 'src/props/property_store.dart';
export 'src/props/property_view.dart';
export 'src/world/camera_director.dart';
export 'src/world/world.dart';
