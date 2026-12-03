import 'dart:io';

import 'package:prismarine_shaders/prismarine_shaders.dart';

import '../util.dart';

/// The backends a slice carries, and the directory each goes to: S2 needs
/// Metal or Vulkan.
const bundleBackends = {'metal_desktop': 'metal', 'vulkan': 'vulkan'};

/// impellerc's arguments for S2: MSL 2.3, for invariant positions and
/// gl_Layer (the patched engine's impellerc).
const impellercArgs = ['--metal-version=2.3'];

/// How impellerc compiles each S2 entry. Metal preserves invariant
/// positions: the exe's main pass tests depth for equality with a depth
/// pass drawn by other vertex shaders. Safe math and Vulkan's float controls
/// stay off and spirv-opt on: on the oracle's frames neither changes a pixel
/// on Vulkan nor costs measurable time on either backend, and fast math
/// moves at most a level on a few pixels (formats/s2/shaders.md "Backend
/// settings"); spirv-opt also shrinks the SPIR-V by about a third.
const bundleEntryOptions = {
  'metal_preserve_invariance': true,
  'metal_safe_math': false,
  'spirv_optimize': true,
};

/// The settings of every bundle a slice or a cook builds.
const bundleSettings = ShaderBundleSettings(
  backends: bundleBackends,
  impellercArgs: impellercArgs,
  entryOptions: bundleEntryOptions,
);

/// One shader-bundle entry for an S2 translation of [stage] (`vert`,
/// `frag`, `comp`, or `vertex`/`fragment`/`compute`) in [file].
Map<String, Object> bundleEntry(String file, String stage) =>
    bundleSettings.entry(file, stage);

/// Where engine builds live under the data root ([findImpellerc]).
List<String> engineRoots(String data) => [
  '$data/engine/flutter/engine/src',
  for (final t in [
    'macos-arm64',
    'macos-x64',
    'linux-x64',
    'linux-arm64',
    'windows-x64',
    'windows-arm64',
  ])
    '$data/engine/$t/src',
];

/// Where slices, refreshes and cooks keep compiled shards
/// (`$MCSM_DATA/cache/shader-shards`), or null without a data directory.
String? defaultShaderShardCache() {
  final data = defaultOutDir();
  return data == null ? null : '$data/cache/shader-shards';
}

/// The impellerc processes that a shader bundle runs at once:
/// `MCSM_SHADER_JOBS`, else one for each logical processor. Each impellerc
/// keeps one processor busy and the bundles do not depend on the count.
int defaultBundleJobs() =>
    int.tryParse(Platform.environment['MCSM_SHADER_JOBS'] ?? '') ??
    Platform.numberOfProcessors;

/// Builds the slice's shader bundles from `<sliceDir>/shaders/programs/`
/// into `<sliceDir>/shaders/bundle/` with S2's settings
/// ([buildShaderBundles]), with [jobs] impellerc processes at once
/// ([defaultBundleJobs] by default).
Future<ShaderBundleReport> buildEffectShaderBundle(
  String sliceDir, {
  required String impellerc,
  int? jobs,
  int shard = shardEntries,
  Set<String>? effects,
  String? cacheDir,
}) => buildShaderBundles(
  '$sliceDir/shaders',
  bundleSettings,
  impellerc: impellerc,
  jobs: jobs ?? defaultBundleJobs(),
  shard: shard,
  effects: effects,
  cacheDir: cacheDir,
);
