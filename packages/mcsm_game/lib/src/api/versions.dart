/// What S2's `EngineGetVersion` answers: a fixed string in Minecraft2.exe
/// (formats/s2/bindings.md).
const engineVersionText = 'v27 - 03/2017';

/// What `PlatformGetBuildVersion` answers: the player's own version, the
/// `version:` of apps/mcsm_player/pubspec.yaml. Platform_PC's answer in
/// the exe is not traced (formats/s2/bindings.md).
const playerBuildVersion = '0.4.11';

/// S2's About text (`about_text` of ui_menu) with its version fields filled
/// as the exe's Menu_About.lua fills them [LOCAL S2 Menu_About.lua].
// alloc: once, when a page with the About text is built.
String aboutText(String template) => template
    .replaceAll('{BUILD_VERSION}', playerBuildVersion)
    .replaceAll('{ENGINE_VERSION}', engineVersionText);
