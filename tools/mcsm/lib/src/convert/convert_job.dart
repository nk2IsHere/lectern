import 'dart:convert';
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';

import '../util.dart';
import 'glb_check.dart';

class ConvertJobResult {
  ConvertJobResult(this.converted, this.skipped, this.failures);
  final int converted, skipped;
  final List<String> failures;
}

String _stem(String name) =>
    name.contains('.') ? name.substring(0, name.lastIndexOf('.')) : name;

/// Converts the named winners of one archive (isolate-friendly; returns plain data).
/// [textureArchives] maps lowercased texture file names to the archive holding the
/// winning copy, so meshes can read each texture's sampler state.
ConvertJobResult runConvertJob({
  required String installDir,
  GameProfile? season,
  required String archivePath,
  required List<String> names,
  required Map<String, String> textureArchives,
  required List<String> symbolNames,
  required String outDir,
  String? skeletonName,
  String? skeletonArchive,
}) {
  final inst = GameInstall.open(installDir, season: season);
  final reg = MetaTypeRegistry.of(inst.profile);
  final syms = MapSymbolNames(symbolNames);
  final opened = <String, Tta4Archive>{};
  Tta4Archive archive(String path) =>
      opened.putIfAbsent(path, () => inst.openArchive(path));
  final bindings = <int, TextureBinding?>{};
  TextureBinding? bind(int crc) => bindings.putIfAbsent(crc, () {
    final file = syms.nameOf(crc);
    if (file == null) return null;
    final uri = '../textures/${safeFileName(_stem(file))}.png';
    final path = textureArchives[file.toLowerCase()];
    final entry = path == null ? null : archive(path).lookup(file);
    if (entry == null) {
      return TextureBinding(
        uri,
        nearest: false,
        wrapS: 'repeat',
        wrapT: 'repeat',
      );
    }
    try {
      final t = TextureInfo.fromMeta(
        MetaFile.parse(archive(path!).open(entry), reg),
      );
      return TextureBinding(
        uri,
        nearest: t.pointSampled,
        wrapS: t.wrapU == 1 ? 'repeat' : 'clamp',
        wrapT: t.wrapV == 1 ? 'repeat' : 'clamp',
      );
    } on TelltaleFormatError {
      return TextureBinding(
        uri,
        nearest: false,
        wrapS: 'repeat',
        wrapT: 'repeat',
      );
    }
  });

  SkeletonInfo? skeleton;
  SkeletonInfo rig() => skeleton ??= SkeletonInfo.fromMeta(
    MetaFile.parse(
      archive(skeletonArchive!).open(
        archive(skeletonArchive).lookup(skeletonName!) ??
            (throw TelltaleFormatError('missing entry', source: skeletonName)),
      ),
      reg,
    ),
  );
  var converted = 0, skipped = 0;
  final failures = <String>[];
  void write(String rel, List<int> bytes) => File('$outDir/$rel')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(bytes);
  try {
    final a = archive(archivePath);
    for (final n in names) {
      final ext = n.contains('.')
          ? n.substring(n.lastIndexOf('.') + 1).toLowerCase()
          : '';
      if (!const {'d3dtx', 'd3dmesh', 'skl', 'anm'}.contains(ext) ||
          (ext == 'anm' && skeletonName == null)) {
        // An animation doesn't name its skeleton: .anm needs --skeleton.
        skipped++;
        continue;
      }
      try {
        final e =
            a.lookup(n) ??
            (throw TelltaleFormatError('missing entry', source: n));
        final f = MetaFile.parse(a.open(e), reg);
        final stem = safeFileName(_stem(n));
        switch (ext) {
          case 'd3dtx':
            final c = convertTexture(TextureInfo.fromMeta(f));
            // The PNG, and S2's further layers, raw texels and KTX2 file.
            for (final (rel, bytes) in c.files(stem)) {
              write('textures/$rel', bytes);
            }
            write(
              'textures/$stem.json',
              utf8.encode(const JsonEncoder.withIndent(' ').convert(c.sidecar)),
            );
          case 'd3dmesh':
            final mesh = f.root as MetaObject;
            final glb = mesh.extra.containsKey('meshData')
                ? convertT3Mesh(
                    T3Mesh.fromMeta(f),
                    textures: bind,
                    names: fileSymbolNames(f, syms),
                  )
                : convertD3dMesh(
                    D3dMesh.fromMeta(f),
                    textures: bind,
                    names: syms,
                  );
            checkGlb(glb);
            write('meshes/$stem.glb', glb);
          case 'anm':
            final c = convertAnimation(
              AnimationData.fromMeta(f),
              skeleton: rig(),
              name: _stem(n),
              skeletonName: skeletonName,
              names: syms,
            );
            checkGlb(c.glb);
            write('animations/$stem.glb', c.glb);
            write(
              'animations/$stem.json',
              utf8.encode(const JsonEncoder.withIndent(' ').convert(c.sidecar)),
            );
          case 'skl':
            final s = SkeletonInfo.fromMeta(f);
            write(
              'skeletons/$stem.json',
              utf8.encode(
                const JsonEncoder.withIndent(' ').convert({
                  'joints': [
                    for (final j in s.joints)
                      {
                        'name': syms.nameOf(j.name) ?? hex64(j.name),
                        'parent': j.parentIndex,
                        'localPos': j.localPos,
                        'localQuat': j.localQuat,
                      },
                  ],
                }),
              ),
            );
        }
        converted++;
      } on TelltaleFormatError catch (err) {
        failures.add('$n: ${err.message}');
      } catch (err) {
        // Tolerant run: any per-file error (I/O, a reader bug) is recorded, never fatal.
        failures.add('$n: $err');
      }
    }
  } on TelltaleFormatError catch (err) {
    failures.add('${baseName(archivePath)}: ${err.message}');
  } finally {
    for (final a in opened.values) {
      a.close();
    }
  }
  return ConvertJobResult(converted, skipped, failures);
}
