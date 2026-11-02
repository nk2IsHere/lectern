/// The D1 driver: a hand-written stand-in for the flow executor that plays
/// the treehouse opening through the runtime API only. The player runs the
/// game's own Lua (mcsm_game's GameSession); this is the runtime's and the
/// audio bridge's regression harness (mcsm_runtime cannot depend on
/// mcsm_game).
library;

export 'src/d1/driver.dart';
