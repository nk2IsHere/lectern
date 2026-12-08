// The player's own option that shows the developer tools: the Debug tab of
// an episode's More Options and the debug keys in play (F1 the panel, F3
// the log, F5 a debug save, F6 the frame recorder, F7 the review, F12 a
// dump, P, [ and the speed keys). In a run that the main menu started it
// also decides the run's record for diagnosis (PlayerArgs.diagnostics),
// once per session.

/// The option in the player's render options, `1` while it is on. Without
/// it the developer tools are off.
const developerKey = 'Player - Developer Options';

/// Whether [prefs] turn the developer tools on.
bool developerOptionsOn(Map<String, String> prefs) =>
    prefs[developerKey] == '1';
