import 'package:telltale/telltale.dart';

/// What the slicer takes from one season's traced Lua and exe rather than
/// from its data files (docs/areas/pipeline.md "Season handling").
class SliceSeason {
  const SliceSeason._({
    required this.jesseMaleSets,
    required this.choiceLogPrefix,
    this.extraRoots = _none,
    this.previousGameSaves = _none,
    this.preloadPackages = false,
    this.preloadPackageRecords = false,
    this.shaders = false,
    this.overlays = false,
  });

  /// The resource sets PlayerChoice.lua enables for male Jesse in the
  /// episode numbered [number] (its config prop's `Episode - Number`).
  final List<String> Function(int? number) jesseMaleSets;

  /// The shipped choice logs' names before the episode digit,
  /// `<prefix><digit><A|B>` (S1 ChoiceStats.lua: `generatedLog10`; S2
  /// SaveLoad.lua: `generatedLog20`); null when the season's are unknown.
  final String? choiceLogPrefix;

  /// Files the season loads by a name no string constant holds, walked as
  /// extra roots when the boot has them.
  final List<String> Function() extraRoots;

  /// The event stores a new game copies the previous season's choices from
  /// (S2's Menu_SaveFileCreator.lua: `"exampleGameSave" ..
  /// string.format("%02d", n)`, its Start Now taking 39, its random pick
  /// any that exists), carried with their pages where the boot has them.
  final List<String> Function() previousGameSaves;

  /// Whether the walk follows the scenes' and dialogs' preload packages
  /// (what the exe preloads with them). S1 ships them too, but its slices
  /// predate this and following them would move every live S1 slice.
  final bool preloadPackages;

  /// Whether the slice records the preload packages of the scenes and
  /// dialogs it holds without walking the files they list, as the source
  /// of the episode's schedule (`mcsm cook --schedule`). A season whose
  /// walk follows them records them with the walk.
  final bool preloadPackageRecords;

  /// Whether the slice carries the season's translated shaders (`shaders/`,
  /// areas/s2.md "The look"): S2 draws with its own SM5 shaders, S1 with our look's.
  final bool shaders;

  /// Whether the slice carries the T3Overlay files the season's Lua names
  /// (`"ui_autoSave.overlay"` for the Save Overlay pref, the loading screen,
  /// the cloud-save icons) with their sprites and textures, for the save
  /// indicator and the loading screen (formats/s2/overlays.md). S1 ships
  /// them too; carrying its Lua-named ones would move every live S1 slice
  /// (its prefs' overlays come through `project_overlay.prop`).
  final bool overlays;

  static List<String> _none() => const [];

  static List<String> _s1Jesse(int? n) => [
    'JesseMale',
    if (n != null) ...['JesseMale$n', 'JesseMaleChores$n'],
  ];

  // PlayerChoice_Set also enables `JesseMaleChores<n>` by name, which S2
  // registers no set for, so the exe's reconfigure skips it.
  static List<String> _s2Jesse(int? n) => [
    'JesseMale',
    if (n != null) 'JesseMale$n',
  ];

  static List<String> _s2Roots() => [
    // Minecraft2.exe loads these by fixed names (its strings beside the
    // DlgSystemSettings and LanguageLookupMap classes).
    'dialog_system_settings.dss',
    'LanguageLookup.llm',
    // PlayerChoice_SetAllTextures sets Jesse's materials to
    // "skM1_" .. propName .. "_" .. part .. suffix .. ".d3dtx" for the
    // look's suffix A–F (PlayerChoice.lua, PC_205_Proj).
    for (final part in ['skin', 'hair', 'clothes'])
      for (final suffix in ['A', 'B', 'C', 'D', 'E', 'F'])
        'skM1_jesse201_$part$suffix.d3dtx',
    // PlayerChoice_SetArmor sets his clothes to "skM1_jesse201" .. clothes
    // .. "_clothes.d3dtx" for each kJesseOutfits entry, and the iron
    // chestplate to "skM1_jesse201_clothes" .. suffix .. "IronChestplate"
    // (PlayerChoice.lua); the recap puts Magnus's or Ellie's armour on him.
    for (final clothes in _s2ArmorClothes)
      'skM1_jesse201${clothes}_clothes.d3dtx',
    for (final suffix in ['A', 'B', 'C', 'D', 'E', 'F'])
      'skM1_jesse201_clothes${suffix}IronChestplate.d3dtx',
    // The episode select names each episode's tile and panel pictures by
    // concatenation, "ui_carouselElementEpisode_image" or
    // "ui_carouselDisplay_image" .. "Episode" .. n, with "_jesse" ..
    // PlayerChoice_Get() where that file exists (Menu_Episodes.lua
    // addEpisodeElement, UI_CarouselElementEpisode.lua GetDisplayImage; n
    // up to ui_episode_info.prop's Episode Count, 5).
    for (final picture in [
      'ui_carouselElementEpisode_image',
      'ui_carouselDisplay_image',
    ])
      for (var n = 1; n <= 5; n++) ...[
        '${picture}Episode$n.d3dtx',
        for (var jesse = 1; jesse <= 12; jesse++)
          '${picture}Episode${n}_jesse$jesse.d3dtx',
      ],
  ];

  /// kJesseOutfits' clothes names besides the iron chestplate
  /// (PlayerChoice.lua).
  static final _s2ArmorClothes = [
    for (var n = 1; n <= 8; n++) 'Armored$n',
    'EllieArmor',
    'MagnusArmor',
    'TimArmor',
    'PremiumArmor',
  ];

  static List<String> _s2PreviousGameSaves() => [
    for (var n = 1; n < 100; n++)
      'exampleGameSave${n.toString().padLeft(2, '0')}.estore',
  ];

  static const s1 = SliceSeason._(
    jesseMaleSets: _s1Jesse,
    choiceLogPrefix: 'generatedLog10',
    preloadPackageRecords: true,
  );

  static const s2 = SliceSeason._(
    jesseMaleSets: _s2Jesse,
    choiceLogPrefix: 'generatedLog20',
    extraRoots: _s2Roots,
    previousGameSaves: _s2PreviousGameSaves,
    preloadPackages: true,
    shaders: true,
    overlays: true,
  );

  static SliceSeason of(GameProfile game) => switch (game.id) {
    GameId.mcsm1 => s1,
    GameId.mcsm2 => s2,
  };
}
