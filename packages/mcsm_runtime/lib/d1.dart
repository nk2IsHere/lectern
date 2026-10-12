/// The D1 driver: SP3's hand-written stand-in for the flow executor that
/// plays the treehouse opening through the runtime API only. Since 4d-2 the
/// player runs the game's own Lua (mcsm_game's GameSession); this stays as
/// the runtime's and the audio bridge's regression harness (mcsm_runtime
/// cannot depend on mcsm_game).
library;

export 'src/d1/driver.dart';
