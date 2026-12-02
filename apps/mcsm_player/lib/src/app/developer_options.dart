// The player's own option that shows the developer tools: the Debug tab of
// an episode's More Options and the keys F1 (the panel), F3 (the log) and
// F7 (the review of the last frames) in play.

/// The option in the player's render options, `1` while it is on. Without
/// it the developer tools are off.
const developerKey = 'Player - Developer Options';

/// Whether [prefs] turn the developer tools on.
bool developerOptionsOn(Map<String, String> prefs) =>
    prefs[developerKey] == '1';
