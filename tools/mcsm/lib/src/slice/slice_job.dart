import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:args/command_runner.dart';
import 'package:fmod_bank/fmod_bank.dart' show FevBank, StringTable;
import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_paths/mcsm_paths.dart'
    show OverlayWriter, gameFormat, listSlashed, mcsmPath;
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:scene/scene.dart';
import 'package:telltale/telltale.dart';

import '../convert/glb_check.dart';
import '../cook/cook_schedule_flow.dart' show engineTextures;
import '../util.dart';
import '../work_pool.dart';
import 'bank_map.dart';
import 'episode_profile.dart';
import 'lua_names.dart';
import 'manifest_agent.dart';
import 'slice_audio.dart';
import 'slice_audit.dart';
import 'slice_choice_logs.dart';
import 'slice_drawable.dart';
import 'slice_material_gltf.dart';
import 'slice_particles.dart';
import 'slice_records_fold.dart';
import 'slice_scripts.dart';
import 'slice_season.dart';
import 'slice_shaders.dart';
import 'slice_work.dart';

part 'slice_audio_out.dart';
part 'slice_clips.dart';
part 'slice_enlighten.dart';
part 'slice_episode.dart';
part 'slice_fscene_out.dart';
part 'slice_input.dart';
part 'slice_lua_files.dart';
part 'slice_manifest.dart';
part 'slice_materials.dart';
part 'slice_records.dart';
part 'slice_rigs.dart';
part 'slice_textures.dart';

String _stem(String n) =>
    n.contains('.') ? n.substring(0, n.lastIndexOf('.')) : n;

/// Converts [scene]'s reference closure into `<outRoot>/slices/<scene stem>/` with a
/// manifest (formats/port/slice.md). Files are converted one at a time;
/// nothing is mass-exported.
///
/// A null [scene] slices [episodeSet]'s whole episode ([EpisodeScenes]):
/// every 3D scene walked like the main one, its agents tagged with their
/// scene, one `.fscene` per 3D scene, and every `ui_*`/`logic*` scene of the
/// boot added, into `slices/<[episodeSliceName]>/`.
///
/// With [intoArchive] the slice is a packed overlay in that folder: its
/// files go into `<name>.zip` as they are made ([sliceStaged] aside), and
/// [SliceResult.archive] finishes it.
Future<SliceResult> runSlice({
  required String installDir,
  String? scene,
  required String outRoot,
  String language = 'english',
  String? episodeSet,
  JesseVoice jesse = JesseVoice.male,
  List<String> addedScenes = const [],
  bool views = false,
  GameProfile? season,
  bool onlyEnlighten = false,
  bool onlyTextures = false,
  bool onlyLogic = false,
  bool onlyShaders = false,
  bool onlyMaterials = false,
  bool onlyPreload = false,
  bool intoArchive = false,
  String? oracleShaders,
  int? threads,
}) => SliceRun(
  installDir: installDir,
  scene: scene,
  outRoot: outRoot,
  language: language,
  episodeSet: episodeSet,
  jesse: jesse,
  addedScenes: addedScenes,
  views: views,
  season: season,
  onlyEnlighten: onlyEnlighten,
  onlyTextures: onlyTextures,
  onlyLogic: onlyLogic,
  onlyShaders: onlyShaders,
  onlyMaterials: onlyMaterials,
  onlyPreload: onlyPreload,
  intoArchive: intoArchive,
  oracleShaders: oracleShaders,
  threads: threads,
).run();

/// One slice: what [runSlice]'s phases share (the mounted boot, its names,
/// the walked closure and the slice being written), one method per phase.
class SliceRun {
  SliceRun({
    required this.installDir,
    this.scene,
    required this.outRoot,
    this.language = 'english',
    this.episodeSet,
    this.jesse = JesseVoice.male,
    this.addedScenes = const [],
    this.views = false,
    this.season,
    this.onlyEnlighten = false,
    this.onlyTextures = false,
    this.onlyLogic = false,
    this.onlyShaders = false,
    this.onlyMaterials = false,
    this.onlyPreload = false,
    this.intoArchive = false,
    this.oracleShaders,
    int? threads,
  }) : threads = threads ?? defaultThreads(),
       arguments = [
         ?scene,
         if (episodeSet != null) '--episode=$episodeSet',
         if (addedScenes.isNotEmpty) '--add-scenes=${addedScenes.join(',')}',
         if (language != 'english') '--language=$language',
         if (views) '--views',
         if (jesse != JesseVoice.male) '--jesse=${jesse.name}',
       ];
  final String installDir;

  /// The arguments of `mcsm slice` after the install that make this slice
  /// whole, as the slice's manifest records them.
  final List<String> arguments;
  final String? scene;
  final String outRoot;
  final String language;
  final String? episodeSet;
  final JesseVoice jesse;
  List<String> addedScenes;

  /// Each script chunk also gets its decompiled view (`--views`).
  final bool views;
  final GameProfile? season;

  /// Only the Enlighten folders (`--only=enlighten`): the walk, then
  /// [_enlighten] alone.
  final bool onlyEnlighten;

  /// Only the textures (`--only=textures`): the walk, then [_textures]
  /// alone, for a change of the texture files that leaves the rest as it is.
  final bool onlyTextures;

  /// What a headless session reads (`--only=logic`): no texels (each
  /// texture's sidecar only), probes, Enlighten folders or shaders, which
  /// only the look reads; an S2 episode's lightmaps would otherwise fill the
  /// disk.
  final bool onlyLogic;

  /// Only the shaders (`--only=shaders`): the walk, the meshes and their
  /// materials (which choose the programs) and [_shaders], for a change of
  /// the effects alone; its `shaders/` replaces a slice's.
  final bool onlyShaders;

  /// Only the materials (`--only=materials`): the walk, the meshes with
  /// their material records and their glTF materials, the materials-only
  /// glTFs and the custom surfaces. The shaders are translated for their
  /// surfaces and left out.
  final bool onlyMaterials;

  /// The folder that keeps the translated programs of the slice's shaders
  /// (`--oracle-shaders`), `<folder>/<slice>/shaders/programs/`, for the
  /// differential test against the app's effects. Null drops them once the
  /// materials stage has read their bodies: the slice keeps their keys.
  final String? oracleShaders;

  /// Only the preload packages' records (`--only=preload`), the walk and then
  /// the records of [_records] that the schedule's cook reads.
  final bool onlyPreload;

  /// Whether the slice is written into its archive ([runSlice]).
  final bool intoArchive;

  /// The threads that convert files side by side. The calling one counts.
  final int threads;

  /// The workers of the phases that convert files side by side.
  late final WorkPool pool;

  // The mount (run).
  late final GameInstall inst;
  late final MetaTypeRegistry reg;
  late final String? episode;
  late final EpisodeProfile? profile;
  late final GameVfs vfs;
  late final List<String> fileNames;
  late final MapSymbolNames syms;
  late final EpisodeScenes? ep;
  late final String main;
  late final List<String> allNames;
  late final MapSymbolNames allSyms;
  late final List<String> early;
  late final List<String> exeNames;
  late final Uint8List? exeBytes;
  late final MapSymbolNames recordNames;
  late final List<LuaScriptNames> scripts;
  late final Set<String> luaConstants;
  late final MenuFiles? menu;
  late final VfsSliceInput input;
  late final Map<String, Set<String>> luaCallbacks;
  late final List<Set<String>> meshFamilies;
  late final Map<String, Set<String>> setFiles;
  late final List<String> luaProps;
  late final String sliceName;
  late final String dir;
  late final SliceGraph g;

  // The slice being written (the phases).
  final assets = <Map<String, Object?>>[];
  late final List<String> warnings;
  final texInfo = <String, TextureFlags>{};
  final skeletons = <String, SkeletonInfo>{};
  late final PropChain chain;
  final rigOf = <String, String>{}; // agentKey → rig output
  final rigMeshes = <String>{};
  StringTable? strings;
  final eventPaths = <String, String>{}; // hex Telltale symbol → event path
  late final MapSymbolNames luaNames;
  final candidateNames = <String>{};
  final materialCrcs = <int>{};
  late final Map<String, Object?> manifest;

  /// The slice's archive when it is written into one.
  OverlayWriter? archive;

  /// The symbols of each record and flow written, by lower-cased path: its
  /// path and the symbols' CRCs in the order of the text.
  final _symbolsOf = <String, (String, List<int>)>{};

  final _clock = Stopwatch()..start();

  /// Prints a step's time, its archive writes and on Linux its CPU time and
  /// file bytes when `MCSM_TIMES` is set.
  static final _times = Platform.environment.containsKey('MCSM_TIMES');
  var _cpuAt = 0, _ioAt = (0, 0);
  final _archiveClock = Stopwatch();

  void _time(String step, int since) {
    if (!_times) return;
    final cpu = procCpuMs(), io = procIo();
    stdout.writeln(
      'time: slice $step ${_clock.elapsedMilliseconds - since} ms, '
      'archive ${_archiveClock.elapsedMilliseconds} ms'
      '${cpu == 0 ? '' : ', cpu ${cpu - _cpuAt} ms'}'
      '${io.$1 == 0 ? '' : ', read ${(io.$1 - _ioAt.$1) >> 20} MB, written ${(io.$2 - _ioAt.$2) >> 20} MB'}',
    );
    _archiveClock.reset();
    _cpuAt = cpu;
    _ioAt = io;
  }

  Future<void> _timed(String step, FutureOr<void> Function() f) async {
    final since = _clock.elapsedMilliseconds;
    if (_times) {
      _cpuAt = procCpuMs();
      _ioAt = procIo();
    }
    await f();
    _time(step, since);
  }

  Future<SliceResult> run() async {
    await _timed('mount', _mount);
    await _timed('roots', _roots);
    pool = await WorkPool.start(
      SliceSetup(
        inst.profile,
        fileNames,
        [...allNames, ...exeNames],
        installDir: installDir,
        enabledSets: profile?.enabledSets,
        menuSets: menu?.sets,
        menuEnabledSets: menu?.enabledSets ?? const {},
      ),
      sliceWork,
      workers: threads > 1 ? threads - 1 : 0,
    );
    if (intoArchive) {
      archive = OverlayWriter(dir, staged: sliceStaged, threads: threads);
    }
    try {
      final walkStart = _clock.elapsedMilliseconds;
      if (_times) {
        _cpuAt = procCpuMs();
        _ioAt = procIo();
      }
      g =
          SliceWalk(
            input,
            language: language,
            outsideBoot: profile == null
                ? null
                : (crc) =>
                      syms.nameOf(crc) == null ? allSyms.nameOf(crc) : null,
          ).walk(
            main,
            sceneSet: ep?.scenes ?? const [],
            dialogScenes: ep?.dialogs ?? const {},
            dialogChainScenes: ep?.chainScenes ?? const {},
            // UI.lua's init adds ui_overlay.scene over every scene (the
            // fades).
            overlayScenes: [
              if (vfs.resolve('ui_overlay.scene') != null &&
                  !addedScenes.any(
                    (a) => a.toLowerCase() == 'ui_overlay.scene',
                  ))
                'ui_overlay.scene',
            ],
            addedScenes: [
              for (final a in addedScenes)
                if (vfs.resolve(a) != null)
                  a
                else
                  ?(() {
                    early.add('added scene $a is not in the boot');
                    return null;
                  })(),
            ],
            extraRoots: luaProps,
            luaCallbacks: luaCallbacks,
            animCover: _animCover,
            dialogHomes: ep?.dialogs ?? dialogSceneMap(input.root, syms.nameOf),
          );
      _time('walk', walkStart);
      warnings = <String>[...early];
      if (onlyEnlighten) {
        await _timed('enlighten', _enlighten);
        final failed = assets.where((a) => a['status'] != 'converted').length;
        return SliceResult(dir, assets.length - failed, failed, 0);
      }
      if (onlyShaders) {
        // The programs a slice keeps follow its meshes and their materials
        // as this run writes them (drawablePasses reads the files).
        await _timed('skeletons', _skeletons);
        await _timed('rigs', _rigs);
        await _timed('meshes', _meshes);
        await _timed('materials', _materials);
        // The tree is written whole, and the bundle step shards it again.
        final old = Directory('$dir/shaders');
        if (old.existsSync()) old.deleteSync(recursive: true);
        await _timed('shaders', _shaders);
        await _timed('translatedOut', _translatedOut);
        final failed = assets.where((a) => a['status'] != 'converted').length;
        return SliceResult(dir, assets.length - failed, failed, 0);
      }
      if (onlyMaterials) {
        await _timed('skeletons', _skeletons);
        await _timed('rigs', _rigs);
        await _timed('meshes', _meshes);
        await _timed('materials', _materials);
        final shaders = Directory('$dir/shaders');
        final had = shaders.existsSync();
        await _timed('shaders', _shaders);
        await _timed('gltfMaterials', _gltfMaterials);
        await _timed('translatedOut', _translatedOut);
        if (!had && shaders.existsSync()) shaders.deleteSync(recursive: true);
        final failed = assets.where((a) => a['status'] != 'converted').length;
        return SliceResult(dir, assets.length - failed, failed, 0);
      }
      if (onlyPreload) {
        await _records(preloadOnly: true);
        final failed = assets.where((a) => a['status'] != 'converted').length;
        return SliceResult(dir, assets.length - failed, failed, 0);
      }
      await _timed('textures', _textures);
      if (onlyTextures) {
        final failed = assets.where((a) => a['status'] != 'converted').length;
        return SliceResult(dir, assets.length - failed, failed, 0);
      }
      await _timed('fonts', _fonts);
      if (!onlyLogic) {
        await _timed('probes', _probes);
        await _timed('enlighten', _enlighten);
      }
      await _timed('skeletons', _skeletons);
      await _timed('rigs', _rigs);
      await _timed('meshes', _meshes);
      await _timed('clips', _clips);
      await _timed('voice', _voice);
      await _timed('banks', _banks);
      await _timed('records', _records);
      await _timed('materials', _materials);
      if (!onlyLogic) {
        await _timed('shaders', _shaders);
        await _timed('gltfMaterials', _gltfMaterials);
        await _timed('translatedOut', _translatedOut);
      }
      await _timed('estores', _estores);
      await _timed('particles', _particles);
      await _timed('flows', _flows);
      await _timed('scripts', _scripts);
      await _timed('resourceSets', _resourceSets);
      await _timed('symbols', _symbols);
      await _timed('manifest', _manifest);
      final r = _clock.elapsedMilliseconds;
      if (_times) {
        _cpuAt = procCpuMs();
        _ioAt = procIo();
      }
      final result = _fscenes();
      _time('fscenes', r);
      return result;
    } on Object {
      archive?.abort();
      rethrow;
    } finally {
      await pool.close();
      vfs.close();
      menu?.vfs.close();
    }
  }

  /// Mounts the boot and reads its names, scripts and menu.
  void _mount() {
    final inst = GameInstall.open(installDir, season: season);
    final reg = MetaTypeRegistry.of(inst.profile);
    if (scene == null && episodeSet == null) {
      throw UsageException('a whole-episode slice needs --episode', '');
    }
    // Mount what the game loads for this scene's episode (formats/telltale/
    // resdesc.md "Episode boot"); scenes held by no episode set (menus) keep
    // the global view.
    final episode = episodeSet ?? inferEpisodeSet(inst, scene!);
    final profile = episode == null
        ? null
        : episodeProfile(inst, episode, jesse: jesse, registry: reg);
    final vfs = profile?.mount(inst) ?? GameVfs.mount(inst, tolerant: true);
    final fileNames = [for (final c in vfs.allCopies()) c.first.name];
    final syms = MapSymbolNames(fileNames);
    EpisodeScenes? ep;
    var missingScenes = const <String>[];
    if (scene == null) {
      ep = episodeScenes(
        (n) => VfsSliceInput(vfs, syms, registry: reg).root(n),
        syms.nameOf,
        episode!,
      );
      if (ep == null) {
        vfs.close();
        throw UsageException(
          'the $episode boot has no logic_game_locations.prop "Script to Scene Map"',
          '',
        );
      }
      // The shared location map names later episodes' scenes too (S2's
      // lists adv_mushroomIsland, which only Ep202's boot holds); the
      // episode never reaches a scene its boot lacks, so it stays out.
      final missing = ep.scenes.where((s) => vfs.resolve(s) == null).toList();
      if (missing.length == ep.scenes.length) {
        vfs.close();
        throw UsageException('no scene of $episode is in its boot', '');
      }
      ep.scenes.removeWhere(missing.contains);
      missingScenes = missing;
      // The UI and logic scenes the episode's Lua adds: every one the boot holds.
      addedScenes = [
        ...addedScenes,
        for (final f in [...fileNames]..sort())
          if (f.toLowerCase().endsWith('.scene') &&
              (f.toLowerCase().startsWith('ui_') ||
                  f.toLowerCase().startsWith('logic')) &&
              !addedScenes.any((a) => a.toLowerCase() == f.toLowerCase()))
            f,
      ];
    }
    final main = scene ?? ep!.main;
    if (profile != null && vfs.resolve(main) == null) {
      vfs.close();
      throw UsageException(
        '$main is not in the ${profile.episodeSet} boot',
        '',
      );
    }
    // Names of every archive entry, for reporting and for the records' symbol names;
    // resolution itself stays within the boot ([syms]).
    final List<String> allNames;
    if (profile == null) {
      allNames = fileNames;
    } else {
      final all = GameVfs.mount(inst, tolerant: true);
      allNames = [for (final c in all.allCopies()) c.first.name];
      all.close();
    }
    final allSyms = MapSymbolNames(allNames);
    final early = <String>[
      for (final m in missingScenes)
        'scene $m of the location map is not in the $episode boot',
      if (profile == null)
        'no episode set holds $main: the global mount is used and --jesse is not applied',
    ];
    List<String> exeNames;
    Uint8List? exeBytes;
    try {
      exeBytes = inst.readExecutable();
      exeNames = SymbolTable.fromExecutable(exeBytes).names.toList();
    } on FileSystemException {
      exeNames = const [];
    }
    final recordNames = MapSymbolNames([...allNames, ...exeNames]);
    final scripts = luaScripts(vfs, inst.cipher).toList();
    final luaConstants = {for (final s in scripts) ...s.strings};
    // The main menu the episode ends in loads from the Menu project's boot.
    final menu = profile == null || scene != null
        ? null
        : menuFiles(inst, profile, jesse, syms, language);
    final input = VfsSliceInput(vfs, syms, gated: menu, registry: reg);
    this.inst = inst;
    this.reg = reg;
    this.episode = episode;
    this.profile = profile;
    this.vfs = vfs;
    this.fileNames = fileNames;
    this.syms = syms;
    this.ep = ep;
    this.main = main;
    this.allNames = allNames;
    this.allSyms = allSyms;
    this.early = early;
    this.exeNames = exeNames;
    this.exeBytes = exeBytes;
    this.recordNames = recordNames;
    this.scripts = scripts;
    this.luaConstants = luaConstants;
    this.menu = menu;
    this.input = input;
  }

  /// The scenes, props and files the Lua names, walked as extra roots.
  void _roots() {
    final ep = this.ep;
    // Scenes the Lua names by string that the boot holds, walked as the
    // episode's 3D scenes: Menu_Main.lua's key art (adv_keyArt101.scene),
    // which MenuUtils_AddScene waits for — without it the main menu after an
    // episode's credits (Game_EndEpisode("Menu", "Menu_Main")) never shows.
    if (ep != null) {
      for (final c in [...luaConstants]..sort()) {
        if (!c.toLowerCase().endsWith('.scene') || vfs.resolve(c) == null) {
          continue;
        }
        final low = c.toLowerCase();
        if (ep.scenes.any((x) => x.toLowerCase() == low) ||
            addedScenes.any((x) => x.toLowerCase() == low)) {
          continue;
        }
        ep.scenes.add(c);
      }
    }
    // Every dialog's script literals (the agent groups a dialog hands to
    // Lua's format patterns: ItemPlacement_SetAgentGroup("anvilPlacement")).
    final dialogLiterals = <String>{
      for (final f in fileNames)
        if (f.toLowerCase().endsWith('.dlog'))
          ...dlogScriptLiterals(input.root(f)),
    };
    // Prop callbacks: the chores the script defining each global function
    // names (CombatZombieAI.lua's ZombieHit → its hit-react chore), played on
    // the agents whose props name the function.
    final luaCallbacks = luaCallbackChores(
      scripts,
      (n) => vfs.resolve(n) != null,
    );
    // Mesh families Lua swaps between by name (a prompt icon's "D3D Mesh":
    // ui_action_promptKeyboard<Key>): each member mesh gets the others as
    // alternates in the scene.
    final meshFamilies = [
      for (final f in luaFamilies(luaConstants, fileNames).values)
        if (f.any((n) => n.toLowerCase().endsWith('.d3dmesh')))
          {
            for (final n in f)
              if (n.toLowerCase().endsWith('.d3dmesh')) n,
          },
    ];
    // Files each mounted set maps, by set name (every copy, not only winners).
    final setFiles = <String, Set<String>>{};
    for (final copies in vfs.allCopies()) {
      for (final c in copies) {
        final set = c.mount.set?.setName;
        if (set != null) (setFiles[set] ??= {}).add(c.name);
      }
    }
    final locationOf = {for (final d in vfs.sets) d.setName: d.logicalName};
    // Props the boot reads: those the game's Lua names
    // by string (project_audio, resourceSets, …), every set's config prop
    // (`<set>.prop`), and the `<Project>` location's props (project.prop, the
    // prefs' parent chain; ResourceLocationGetNames): walked as extra roots.
    final luaProps = <String>{
      ...luaNamedFiles([
        ...luaConstants,
        for (final d in vfs.sets) d.setName,
      ], (n) => vfs.resolve(n) != null),
      for (final MapEntry(key: set, value: files) in setFiles.entries)
        if (locationOf[set] == '<Project>')
          for (final f in files)
            if (f.toLowerCase().endsWith('.prop')) f,
      // prefs "Agent Map" (project_general): ActorToAgent's actor → agent map.
      if (vfs.resolve('_agents.amap') != null) '_agents.amap',
      // Files Lua names by concatenation (the QTE prompts' keyboard chores and
      // meshes).
      ...luaFamilyFiles(luaConstants, fileNames),
      // Dialogs Lua names by a constant plus a number (the closing credits,
      // ui_credits<episode>.dlog).
      ...luaNumberedDialogs(luaConstants, fileNames),
      // Textures Lua names in a Text2 image tag by concatenation (the
      // legend's button glyphs, ui_legend_<button>.d3dtx).
      ...luaTagTextures(luaConstants, fileNames),
      // A character's textures Lua names around a constant (Jesse's prison
      // and trustee clothes, skM1_<name>_clothes<suffix>.d3dtx).
      ...luaCharacterTextures(luaConstants, fileNames),
      // Files Lua names by string.format (the crafting and item-placement
      // slot chores).
      ...luaFormatFiles([
        for (final sc in scripts)
          for (final c in sc.strings)
            if (c.contains('%')) (c, [...sc.strings, ...dialogLiterals]),
      ], fileNames),
      // Every input map of the mount: Lua names them by string, in any case
      // and with or without the extension.
      for (final f in fileNames)
        if (f.toLowerCase().endsWith('.imap')) f,
      // Files the season loads by names no constant holds (SliceSeason),
      // from the episode's boot or the main menu's (the episode select's
      // pictures).
      for (final n in SliceSeason.of(inst.profile).extraRoots())
        ?input.nameOf(crc64OfName(n)),
    }.toList()..sort();
    final sliceName = ep == null
        ? _stem(main)
        : episodeSliceName(episode!, female: jesse == JesseVoice.female);
    final dir = '$outRoot/slices/${safeFileName(sliceName)}';
    this.luaCallbacks = luaCallbacks;
    this.meshFamilies = meshFamilies;
    this.setFiles = setFiles;
    this.luaProps = luaProps;
    this.sliceName = sliceName;
    this.dir = dir;
  }

  /// The joint names that each animation can move, by lower-cased name,
  /// and the joints of each skeleton, null for a file that does not read.
  final _animJoints = <String, Set<int>?>{};
  final _skeletonJoints = <String, (Set<int>, int)?>{};

  /// Returns how many of [skl]'s joints [anm] moves and how many it has. A
  /// joint moves by a skeletal pose's bone (0 pads the bone lists), by S2's
  /// compressed tracks' bone or by a keyed transform with its name, matched
  /// by name as the exe binds an animation to an agent's skeleton at play
  /// time. Each file is read once.
  (int, int) _animCover(String anm, String skl) {
    final a = _animJoints.putIfAbsent(anm.toLowerCase(), () {
      try {
        final f = input.file(anm);
        if (f == null) return null;
        final anim = AnimationData.fromMeta(f);
        return {
          for (final v in anim.values) ...[
            for (final b in [...?v.skeletal?.bones, ...?v.tracks?.bones])
              if (b != 0) b,
            if (v.transformKeys != null) v.name,
          ],
        };
      } on TelltaleFormatError {
        return null;
      }
    });
    final k = _skeletonJoints.putIfAbsent(skl.toLowerCase(), () {
      try {
        final f = input.file(skl);
        if (f == null) return null;
        final sk = SkeletonInfo.fromMeta(f);
        return ({for (final j in sk.joints) j.name}, sk.joints.length);
      } on TelltaleFormatError {
        return null;
      }
    });
    if (a == null || k == null) return (0, 0);
    final (joints, count) = k;
    if (count == 0) return (0, 0);
    return (a.where(joints.contains).length, count);
  }

  /// Writes [bytes] as the file [rel] of the slice. A record or flow's
  /// [symbols] are [recordSymbols] of its bytes, which this finds when they
  /// are not given.
  void write(String rel, List<int> bytes, {List<int>? symbols}) {
    final low = rel.toLowerCase();
    if (low.startsWith('json/') || low.startsWith('flows/')) {
      final at = _symbolsOf[low]?.$1 ?? rel;
      _symbolsOf[low] = (at, symbols ?? recordSymbols(bytes));
    }
    if (archive case final a?) {
      _archiveClock.start();
      a.write(rel, bytes);
      _archiveClock.stop();
    } else {
      File('$dir/$rel')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(bytes);
    }
  }

  /// Whether the slice holds the file [rel] so far.
  bool written(String rel) =>
      archive?.exists(rel) ?? File('$dir/$rel').existsSync();

  String jsonText(Object? v) => const JsonEncoder.withIndent(' ').convert(v);

  /// Runs [convert] for one asset; records it as converted or failed, never throws.
  void asset(
    String source,
    String kind,
    List<String> Function() convert, {
    Map<String, Object?> extra = const {},
  }) {
    try {
      assets.add({
        'source': source,
        'kind': kind,
        'outputs': convert(),
        'status': 'converted',
        ...extra,
      });
    } catch (e, st) {
      assets.add({
        'source': source,
        'kind': kind,
        'outputs': <String>[],
        'status': 'failed',
        'error': e is TelltaleFormatError ? e.message : '$e',
        // Where it stopped, for a failure that isn't the file's format (a
        // stage's own error names no place).
        if (e is! TelltaleFormatError)
          'at': e is PoolFailure ? e.at : '$st'.split('\n').take(8).join('\n'),
        ...extra,
      });
    }
  }

  /// Runs [count] jobs that [job] makes on the workers and records the
  /// output of the job at index i as the asset [source] of i, of [kind] and
  /// with [extra] of i, its files written in order. A job's [PoolOutput.value]
  /// is the list of each record's [recordSymbols] when it is a list.
  Future<void> pooledAssets(
    int count, {
    required String Function(int i) source,
    required String kind,
    required PoolJob Function(int i) job,
    Map<String, Object?> Function(int i)? extra,
  }) => pool.run(
    count,
    job,
    (i, out, error, stack) => asset(source(i), kind, () {
      if (error != null) Error.throwWithStackTrace(error, stack!);
      final symbols = out!.value is List ? out.value! as List : null;
      for (final (k, (rel, bytes)) in out.files.indexed) {
        write(rel, bytes, symbols: symbols?[k] as List<int>?);
      }
      return [for (final (rel, _) in out.files) rel];
    }, extra: extra?.call(i) ?? const {}),
  );

  MetaFile need(String name) =>
      input.file(name) ??
      (throw TelltaleFormatError('missing entry', source: name));

  /// A typed-JSON record of [n] under `json/<ext>/`.
  void record(String n, String ext) => asset(n, 'record', () {
    final f = need(n);
    final rel = 'json/$ext/${safeFileName(n)}.json';
    write(
      rel,
      utf8.encode(
        jsonText(metaFileToJson(f, names: fileSymbolNames(f, recordNames))),
      ),
    );
    return [rel];
  });

  TextureBinding? bind(int crc) {
    final file = syms.nameOf(crc);
    if (file == null) return null;
    final uri = '../textures/${safeFileName(_stem(file))}.png';
    final t = texInfo[file.toLowerCase()] ?? _partTexture(file);
    return TextureBinding(
      uri,
      nearest: t?.pointSampled ?? false,
      wrapS: (t?.wrapU ?? 1) == 1 ? 'repeat' : 'clamp',
      wrapT: (t?.wrapV ?? 1) == 1 ? 'repeat' : 'clamp',
    );
  }

  late final Set<String> _textureSet = {
    for (final t in g.files['d3dtx'] ?? const <String>{}) t.toLowerCase(),
    for (final t in engineTextures)
      if (input.vfs.resolve(t) != null) t.toLowerCase(),
  };

  /// The texture info of [file] for a part that writes meshes without the
  /// textures, as `_textures` reads it for a whole slice: only a texture of
  /// the slice's set, else null.
  TextureFlags? _partTexture(String file) {
    if (!onlyMaterials && !onlyShaders) return null;
    final low = file.toLowerCase();
    if (!_textureSet.contains(low)) return null;
    try {
      return texInfo[low] = TextureFlagsOf.of(TextureInfo.fromMeta(need(file)));
    } on TelltaleFormatError {
      return null;
    }
  }

  SkeletonInfo skeleton(String name) => skeletons.putIfAbsent(
    name.toLowerCase(),
    () => SkeletonInfo.fromMeta(need(name)),
  );

  // An agent's identity: its name, `@<scene>` when tagged (an episode's
  // scenes can share names with different rigs).
  String agentKey(SliceAgent a) =>
      a.scene == null ? a.name : '${a.name}@${a.scene}';

  Uint8List raw(String name) =>
      input.bytesOf(name) ??
      (throw TelltaleFormatError('missing entry', source: name));
}

/// Returns true for a file [rel] that a slice written into its archive
/// keeps loose until it is finished, as a later phase reads it or writes it
/// again. These are the meshes and rigs, the materials, the shaders and
/// their bundles, the scripts and their views, and the top-level records.
bool sliceStaged(String rel) {
  final cut = rel.indexOf('/');
  return cut < 0 ||
      const {
        'meshes',
        'rigs',
        'materials',
        'shaders',
        'scripts',
      }.contains(rel.substring(0, cut).toLowerCase());
}

/// A symbol or handle of a typed-JSON record, as the records write it.
final _symbolPattern = RegExp(r'"\$(?:sym|handle)": "([0-9a-f]{16})"');

/// Returns the CRCs of the symbols and handles of the record or flow
/// [bytes] in the order of its text.
List<int> recordSymbols(List<int> bytes) => [
  for (final m in _symbolPattern.allMatches(latin1.decode(bytes)))
    hexToInt(m[1]!),
];

String _fscenePath(String scene) =>
    'scenes/${safeFileName(_stem(scene))}.fscene';

/// Returns the 64-bit value of the 16 hex digits [h].
int hexToInt(String h) =>
    (int.parse(h.substring(0, 8), radix: 16) << 32) |
    int.parse(h.substring(8), radix: 16);
