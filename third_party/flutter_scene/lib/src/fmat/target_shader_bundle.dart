import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:code_assets/code_assets.dart';
import 'package:data_assets/data_assets.dart';
import 'package:flutter_gpu_shaders/build.dart';
import 'package:hooks/hooks.dart';

import '../generated_assets/engine_identity.dart';
import '../generated_assets/generated_assets.dart';
import '../generated_assets/generated_file_names.dart';
import '../generated_assets/generated_tree.dart';
import '../gpu/web/shader_bundle_generated.dart' as fb;
import '../importer/build_cache.dart' show buildCacheRevision;
import 'framework_shaders.dart';

export '../generated_assets/generated_assets.dart' show ShaderBundleBackend;

/// Controls where a target-specific shader bundle is published.
enum TargetShaderBundleAssetMode {
  /// Copy the trimmed bundle into the app's `flutter_scene_generated/`
  /// directory, resolvable by bundle name with `resolveShaderBundleKey`. The
  /// default, and identical on every Flutter channel.
  generatedTree,

  /// Require Dart data assets and fail the build when the current toolchain did
  /// not enable them for hooks.
  dataAssetsRequired,

  /// Removed. Kept so an upgraded hook fails with instructions instead
  /// of an undefined name.
  @Deprecated(
    'Removed in 0.21.0. Generated assets go into flutter_scene_generated/ and load by source path on every channel. Use generatedTree, then run `dart run flutter_scene:init`.',
  )
  legacyOnly,

  /// Removed. Kept so an upgraded hook fails with instructions instead
  /// of an undefined name.
  @Deprecated(
    'Removed in 0.21.0. Generated assets go into flutter_scene_generated/ and load by source path on every channel. Use generatedTree, then run `dart run flutter_scene:init`.',
  )
  dataAssetsIfAvailable,
}

/// Builds a shader bundle and removes backends the target cannot use.
///
/// TODO(shader-bundle-cache): the compiler runs on every hook rerun, since only
/// [stamp] callers skip it. Stamping the manifest and its sources here would let
/// an unrelated asset edit skip the compile.
///
/// In [TargetShaderBundleAssetMode.generatedTree] the trimmed bundle is copied
/// into the app's generated tree, recorded under the manifest name it was built
/// from. [copyToGeneratedTree] turns that off for a caller that publishes the
/// bundle itself (`buildMaterials`), and [owner] names the package the bundle
/// belongs to when the app's hook builds a dependency's shaders.
///
/// [pruneGeneratedTree] drops a tree copy the data-asset registration replaces.
Future<void> buildTargetShaderBundleJson({
  required BuildInput buildInput,
  required BuildOutputBuilder buildOutput,
  required String manifestFileName,
  List<Uri> includeDirectories = const [],
  TargetShaderBundleAssetMode assetMode =
      TargetShaderBundleAssetMode.generatedTree,
  String? dataAssetName,
  int? glesLanguageVersion,
  bool copyToGeneratedTree = true,
  bool pruneGeneratedTree = true,
  String? owner,
  String? stamp,
  String? fileVariant,
}) async {
  // ignore: deprecated_member_use_from_same_package
  if (assetMode == TargetShaderBundleAssetMode.legacyOnly) {
    throwRemovedAssetMode(
      'TargetShaderBundleAssetMode.legacyOnly',
      'TargetShaderBundleAssetMode.generatedTree',
    );
  }
  // ignore: deprecated_member_use_from_same_package
  if (assetMode == TargetShaderBundleAssetMode.dataAssetsIfAvailable) {
    throwRemovedAssetMode(
      'TargetShaderBundleAssetMode.dataAssetsIfAvailable',
      'TargetShaderBundleAssetMode.generatedTree',
    );
  }
  final emitDataAssets =
      buildInput.config.buildDataAssets &&
      assetMode == TargetShaderBundleAssetMode.dataAssetsRequired;
  // flutter_scene's own shaders/ goes last, so a raw shader can
  // `#include <scene_inputs.glsl>` (or the noise library) without the caller
  // resolving the package, and a same-named file of the caller's still wins.
  final searchPath = [...includeDirectories, await frameworkShaderInclude()];
  // mcsm P44: every file the manifest's shaders `#include` (transitively) is
  // a build input. impellerc writes no depfile in --shader-bundle mode on our
  // engines, so flutter_gpu_shaders tracked only the manifest and its
  // top-level files: an edit to an included .glsl alone left the old bundle
  // in place. Declared before the compile, so a failed compile still names
  // them for the rerun.
  buildOutput.dependencies.addAll(
    shaderBundleIncludeDependencies(
      packageRoot: buildInput.packageRoot,
      manifestUri: buildInput.packageRoot.resolve(manifestFileName),
      includeDirectories: searchPath,
    ),
  );
  final result = await buildShaderBundleJson(
    buildInput: buildInput,
    buildOutput: buildOutput,
    manifestFileName: manifestFileName,
    includeDirectories: searchPath,
    assetMode: switch (assetMode) {
      TargetShaderBundleAssetMode.generatedTree =>
        ShaderBundleAssetMode.legacyOnly,
      TargetShaderBundleAssetMode.dataAssetsRequired =>
        ShaderBundleAssetMode.dataAssetsRequired,
      // Rejected above, before anything is compiled.
      _ => ShaderBundleAssetMode.legacyOnly,
    },
    dataAssetName: dataAssetName,
    glesLanguageVersion: glesLanguageVersion,
  );
  final output = File.fromUri(result.outputFile);
  final backends = shaderBundleBackendsForBuild(buildInput);
  var bytes = trimShaderBundle(output.readAsBytesSync(), backends);
  // mcsm P34: a vertex stage's `mcsm_viewport_index` output picks the
  // viewport on Metal.
  if (backends.contains(ShaderBundleBackend.metalDesktop)) {
    bytes = metalViewportIndexBundle(bytes);
  }
  // mcsm P8: Metal libraries compiled now, so the engine loads them instead
  // of compiling the source at run time (prismarine's
  // third_party/flutter_engine patch 0004; an engine without it keeps
  // compiling the source).
  if (backends.contains(ShaderBundleBackend.metalDesktop)) {
    bytes = await precompileMetalShaderBundle(
      bytes,
      scratch: Directory.fromUri(
        buildInput.outputDirectory.resolve('metal_precompile/'),
      ),
    );
  }
  output.writeAsBytesSync(bytes);

  if (!copyToGeneratedTree) return;

  final bundleFileName = result.outputFile.pathSegments.last;
  final id = bundleFileName.endsWith('.shaderbundle')
      ? bundleFileName.substring(
          0,
          bundleFileName.length - '.shaderbundle'.length,
        )
      : bundleFileName;
  if (emitDataAssets) {
    if (!pruneGeneratedTree) return;
    // A tree left by an earlier build would ship the same bundle twice.
    GeneratedAssetTree.openExisting(
        buildInput.packageRoot,
        buildInput.packageName,
      )
      ?..dropOwned(
        GeneratedAssetFamily.shaderBundle,
        owner: owner ?? buildInput.packageName,
      )
      ..save();
    return;
  }

  final tree = GeneratedAssetTree.open(
    buildInput.packageRoot,
    buildInput.packageName,
  )..requireAssetEntry();
  final target = shaderBundleTargetKey(buildInput);
  final variant = fileVariant ?? await engineIdentity();
  final copyUri = tree.fileUri(
    GeneratedAssetFamily.shaderBundle,
    nameId: id,
    extension: '.shaderbundle',
    variant: variant,
    target: target,
  );
  writeGeneratedBytes(copyUri, bytes);
  tree
    ..recordFile(
      family: GeneratedAssetFamily.shaderBundle,
      id: id,
      uri: copyUri,
      stamp: stamp ?? fnv1aHex(bytes),
      owner: owner,
      target: target,
    )
    ..save();
}

/// Returns the backend set needed by [buildInput].
///
/// A config with no code assets names no target OS, which is web and also the
/// data-asset-only invocation `flutter run` makes for a native target. Both
/// resolve to GLES, so the native one must never overwrite the target build's
/// outputs; [shaderBundleTargetKey] is what keeps them apart in the tree.
///
/// That native data-only pass still compiles a GLES set no native app loads. A
/// tree that lists its target directories (flutter_scene's own does) puts it in
/// the web-only directory, so a native app does not ship it, but the compile
/// cannot be dropped here. Its hook input is byte-identical to a real web
/// build's (both just `data_assets/data`, no code config, no target OS), and
/// web genuinely needs the GLES set, so nothing the hook can read tells the
/// wasteful native pass from the required web one. The invoker knows the target
/// platform but never puts it on a data-asset-only input.
/// `generated_target_isolation_test.dart` locks that indistinguishability.
///
/// TODO(hook-target-invocations): dropping the compile needs an upstream change,
/// the invoker naming the target platform (or final artifact) on data-asset-only
/// inputs, or flutter_tools not making the redundant native data pass. Revisit
/// if a Flutter release adds such a field.
Set<ShaderBundleBackend> shaderBundleBackendsForBuild(BuildInput buildInput) =>
    buildInput.config.buildCodeAssets
    ? shaderBundleBackendsForOS(_targetOSName(buildInput) ?? _unnamedTargetOS)
    : shaderBundleBackendsForOS(null);

/// Stands in for a code-asset config that names no target OS.
///
/// No arm claims it, so it selects the portable set, which is what an
/// unrecognized name gets. A config this malformed should not reach a hook, and
/// if one does it must not be mistaken for the unset case, which means web and
/// takes the GLES set alone.
const String _unnamedTargetOS = 'unnamed';

/// The target OS named in [buildInput]'s code-asset config, or null when no
/// string is there to read.
///
/// Read off the config JSON rather than through `config.code.targetOS`, which
/// parses the name into an `OS`. That set was closed until
/// `package:code_assets` 2.0.0, and the older versions this package still
/// supports throw on a name they do not know instead of minting one, so the
/// typed accessor turns an embedder for a platform `dart:ffi` cannot name into
/// a crashed build hook. Apple's tvOS and watchOS are two of those.
///
/// The name is a plain string in the protocol syntax on both sides, and a
/// string is all backend selection needs. Nothing here may throw on a shape it
/// did not expect, since not throwing on an unfamiliar config is the whole
/// point.
String? _targetOSName(BuildInput buildInput) {
  final extensions = buildInput.config.json['extensions'];
  final code = extensions is Map ? extensions['code_assets'] : null;
  final os = code is Map ? code['target_os'] : null;
  return os is String ? os : null;
}

/// The leading part of a compiled bundle's build stamp, before its shader
/// sources: the format revision, the backends this target needs, and the
/// engine the bundle is being compiled for.
///
/// The engine belongs in the stamp because a shader bundle is only valid for
/// the engine that consumes it, so switching Flutter versions must recompile
/// even when every shader source is untouched. [what] names the bundle.
Future<String> shaderBundleStamp(BuildInput buildInput, String what) async =>
    'rev=$buildCacheRevision $what target=${shaderBundleTargetKey(buildInput)} '
    '${await engineIdentity()}'
    // mcsm P8: the Metal compiler that precompiled the bundle's libraries.
    '${shaderBundleBackendsForBuild(buildInput).contains(ShaderBundleBackend.metalDesktop) ? ' metal=${await metalCompilerIdentity()}' : ''}';

/// mcsm P8: the flags of the precompile. No `-std` or `-mmacosx-version-min`:
/// the toolchain's defaults (the SDK's macOS and newest language) generate
/// what the run-time compile (`newLibraryWithSource`, default options, the
/// newest language) generates, pixel for pixel; targeting the app's minimum
/// macOS (12.0, AIR v24) didn't (a few pixels moved). A library newer than the
/// running macOS fails to load, and the engine then compiles the source
/// (patch 0004), so older systems still work.
const List<String> metalPrecompileFlags = [];

String? _metalCompilerIdentity;

/// mcsm P8: `xcrun metal --version` (first line), or `none` when the Metal
/// toolchain isn't installed (bundles then carry source only).
Future<String> metalCompilerIdentity() async {
  if (_metalCompilerIdentity != null) return _metalCompilerIdentity!;
  var id = 'none';
  if (Platform.isMacOS) {
    try {
      final r = await Process.run('xcrun', ['-sdk', 'macosx', 'metal', '--version']);
      if (r.exitCode == 0) {
        id =
            '${(r.stdout as String).split('\n').first.trim().replaceAll(' ', '_')}'
            '[${metalPrecompileFlags.join(',')}]';
      }
    } on ProcessException {
      // No Xcode: source only.
    }
  }
  return _metalCompilerIdentity = id;
}

/// mcsm P8: [bytes] with each metal_desktop shader's MSL source also compiled
/// to a Metal library (`xcrun metal` → .metallib) in the backend's `compiled`
/// field. The source stays, so an engine without patch 0004 still works. Without
/// the Metal toolchain (or off macOS) the bundle is returned unchanged.
Future<Uint8List> precompileMetalShaderBundle(
  Uint8List bytes, {
  required Directory scratch,
}) async {
  if (await metalCompilerIdentity() == 'none') return bytes;
  final bundle = fb.ShaderBundle(bytes);
  final shaders = bundle.shaders;
  if (shaders == null) return bytes;
  scratch.createSync(recursive: true);
  final compiled = await Future.wait([
    for (var i = 0; i < shaders.length; i++)
      _compileMetal(shaders[i].metalDesktop?.shader, scratch, i),
  ]);
  return fb.ShaderBundleObjectBuilder(
    formatVersion: bundle.formatVersion,
    shaders: [
      for (var i = 0; i < shaders.length; i++)
        _copyShader(shaders[i], ShaderBundleBackend.values.toSet(),
            metalDesktopCompiled: compiled[i]),
    ],
  ).toBytes('IPSB');
}

Future<List<int>?> _compileMetal(
  List<int>? source,
  Directory scratch,
  int index,
) async {
  if (source == null || source.isEmpty) return null;
  final src = File('${scratch.path}/shader_$index.metal')
    ..writeAsBytesSync(source);
  final lib = File('${scratch.path}/shader_$index.metallib');
  final r = await Process.run('xcrun', [
    '-sdk',
    'macosx',
    'metal',
    ...metalPrecompileFlags,
    '-o',
    lib.path,
    src.path,
  ]);
  if (r.exitCode != 0) {
    throw Exception(
      'xcrun metal failed for shader $index:\n${r.stdout}\n${r.stderr}',
    );
  }
  final out = lib.readAsBytesSync();
  src.deleteSync();
  lib.deleteSync();
  return out;
}

/// Stable build-cache key for the selected shader backends. Recorded on every
/// output that is only valid for them, and matched against
/// `currentShaderTarget` at runtime.
String shaderBundleTargetKey(BuildInput buildInput) =>
    shaderTargetKey(shaderBundleBackendsForBuild(buildInput));

/// Rebuilds [bytes] with only [backends].
Uint8List trimShaderBundle(Uint8List bytes, Set<ShaderBundleBackend> backends) {
  final bundle = fb.ShaderBundle(bytes);
  final shaders = bundle.shaders;
  if (shaders == null) {
    throw const FormatException('Shader bundle has no shaders.');
  }
  return fb.ShaderBundleObjectBuilder(
    formatVersion: bundle.formatVersion,
    shaders: [for (final shader in shaders) _copyShader(shader, backends)],
  ).toBytes('IPSB');
}

/// mcsm P34: a vertex output named `mcsm_viewport_index` (GLSL
/// `flat out uint mcsm_viewport_index;`) becomes Metal's
/// `[[viewport_array_index]]` in the bundle's metal_desktop source: each
/// primitive goes to that viewport of the pass's viewport array (the mcsm7
/// engine's `mcsmSetViewports`). impellerc's SPIRV-Cross refuses
/// `gl_ViewportIndex` below MSL 2.1, while the source is compiled (P8, or by
/// the engine at run time) with the newest language. Other backends keep it
/// as a plain output nobody reads. Bundles without it are returned as they
/// are.
Uint8List metalViewportIndexBundle(Uint8List bytes) {
  final bundle = fb.ShaderBundle(bytes);
  final shaders = bundle.shaders;
  if (shaders == null) return bytes;
  final user = RegExp(
    r'\b(?:uint|int)\s+mcsm_viewport_index\s*\[\[user\([^\]]*\)\]\]',
  );
  final sources = <int, List<int>>{};
  for (var i = 0; i < shaders.length; i++) {
    final src = shaders[i].metalDesktop?.shader;
    if (src == null) continue;
    final text = utf8.decode(src, allowMalformed: true);
    if (!user.hasMatch(text)) continue;
    sources[i] = utf8.encode(
      text.replaceAll(user, 'uint mcsm_viewport_index [[viewport_array_index]]'),
    );
  }
  if (sources.isEmpty) return bytes;
  return fb.ShaderBundleObjectBuilder(
    formatVersion: bundle.formatVersion,
    shaders: [
      for (var i = 0; i < shaders.length; i++)
        _copyShader(shaders[i], ShaderBundleBackend.values.toSet(),
            metalDesktopSource: sources[i]),
    ],
  ).toBytes('IPSB');
}

fb.ShaderObjectBuilder _copyShader(
  fb.Shader shader,
  Set<ShaderBundleBackend> backends, {
  List<int>? metalDesktopCompiled,
  List<int>? metalDesktopSource,
}) => fb.ShaderObjectBuilder(
  name: shader.name,
  metalIos: backends.contains(ShaderBundleBackend.metalIos)
      ? _copyBackend(shader.metalIos)
      : null,
  metalDesktop: backends.contains(ShaderBundleBackend.metalDesktop)
      ? _copyBackend(
          shader.metalDesktop,
          compiled: metalDesktopCompiled,
          source: metalDesktopSource,
        )
      : null,
  openglEs: backends.contains(ShaderBundleBackend.openglEs)
      ? _copyBackend(shader.openglEs)
      : null,
  vulkan: backends.contains(ShaderBundleBackend.vulkan)
      ? _copyBackend(shader.vulkan)
      : null,
);

fb.BackendShaderObjectBuilder? _copyBackend(
  fb.BackendShader? shader, {
  List<int>? compiled,
  List<int>? source,
}) {
  if (shader == null) return null;
  return fb.BackendShaderObjectBuilder(
    compiled: compiled ?? shader.compiled,
    stage: shader.stage,
    entrypoint: shader.entrypoint,
    inputs: shader.inputs?.map(_copyInput).toList(),
    uniformStructs: shader.uniformStructs?.map(_copyUniformStruct).toList(),
    uniformTextures: shader.uniformTextures?.map(_copyUniformTexture).toList(),
    shader: source ?? shader.shader,
  );
}

fb.ShaderInputObjectBuilder _copyInput(fb.ShaderInput input) =>
    fb.ShaderInputObjectBuilder(
      name: input.name,
      location: input.location,
      $set: input.$set,
      binding: input.binding,
      type: input.type,
      bitWidth: input.bitWidth,
      vecSize: input.vecSize,
      columns: input.columns,
      offset: input.offset,
    );

fb.ShaderUniformStructObjectBuilder _copyUniformStruct(
  fb.ShaderUniformStruct uniform,
) => fb.ShaderUniformStructObjectBuilder(
  name: uniform.name,
  extRes0: uniform.extRes0,
  $set: uniform.$set,
  binding: uniform.binding,
  sizeInBytes: uniform.sizeInBytes,
  fields: uniform.fields?.map(_copyUniformField).toList(),
);

fb.ShaderUniformStructFieldObjectBuilder _copyUniformField(
  fb.ShaderUniformStructField field,
) => fb.ShaderUniformStructFieldObjectBuilder(
  name: field.name,
  type: field.type,
  offsetInBytes: field.offsetInBytes,
  elementSizeInBytes: field.elementSizeInBytes,
  totalSizeInBytes: field.totalSizeInBytes,
  arrayElements: field.arrayElements,
  vecSize: field.vecSize,
  columns: field.columns,
);

fb.ShaderUniformTextureObjectBuilder _copyUniformTexture(
  fb.ShaderUniformTexture texture,
) => fb.ShaderUniformTextureObjectBuilder(
  name: texture.name,
  extRes0: texture.extRes0,
  $set: texture.$set,
  binding: texture.binding,
);

/// mcsm P44: the files the shaders of the bundle manifest at [manifestUri]
/// `#include`, transitively, resolved as impellerc resolves them: the
/// manifest's directory first, then [includeDirectories] in order (impellerc's
/// own shader_lib, between the two, holds nothing our shaders include). Entry
/// `file` paths are relative to [packageRoot], as impellerc runs there. Files
/// that don't resolve are left out (impellerc reports them).
List<Uri> shaderBundleIncludeDependencies({
  required Uri packageRoot,
  required Uri manifestUri,
  required List<Uri> includeDirectories,
}) {
  final manifest = jsonDecode(File.fromUri(manifestUri).readAsStringSync());
  final roots = <Uri>[
    if (manifest is Map)
      for (final entry in manifest.values)
        if (entry is Map && entry['file'] is String)
          packageRoot.resolve(entry['file'] as String),
  ];
  final search = [manifestUri.resolve('./'), ...includeDirectories];
  final include = RegExp(r'^\s*#\s*include\s*[<"]([^>"]+)[>"]', multiLine: true);
  final seen = <String>{};
  final found = <Uri>[];
  void scan(Uri file) {
    final source = File.fromUri(file);
    if (!source.existsSync()) return;
    for (final m in include.allMatches(source.readAsStringSync())) {
      final name = m.group(1)!;
      // A quoted include is looked up beside its includer first.
      final dirs = [
        if (m.group(0)!.contains('"')) file.resolve('./'),
        ...search,
      ];
      for (final dir in dirs) {
        final candidate = dir.resolve(name);
        if (!File.fromUri(candidate).existsSync()) continue;
        final key = File.fromUri(candidate).absolute.path;
        if (seen.add(key)) {
          found.add(candidate);
          scan(candidate);
        }
        break;
      }
    }
  }

  for (final root in roots) {
    scan(root);
  }
  return found;
}
