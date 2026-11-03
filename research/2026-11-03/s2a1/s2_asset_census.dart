// S2a probe: reads every winning S2 .d3dtx and .d3dmesh with the telltale
// reader (read only, nothing written) and counts texture region layouts per
// texture layout, and mesh vertex attributes (semantic, format, set), buffer
// formats, flags and batch facts.
// dart --packages=<worktree>/.dart_tool/package_config.json s2_asset_census.dart <install> [tex|mesh] [--glob=substr]
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final inst = GameInstall.open(args[0]);
  final what = args.length > 1 ? args[1] : 'both';
  final glob = args
      .firstWhere((a) => a.startsWith('--glob='), orElse: () => '--glob=')
      .substring(7)
      .toLowerCase();
  final reg = MetaTypeRegistry.of(inst.profile);
  final vfs = GameVfs.mount(inst, tolerant: true);
  final count = <String, int>{};
  final example = <String, String>{};
  void inc(String k, String name) {
    count[k] = (count[k] ?? 0) + 1;
    example.putIfAbsent(k, () => name);
  }

  var fail = 0;
  for (final copies in vfs.allCopies()) {
    final c = copies.first;
    final low = c.name.toLowerCase();
    if (glob.isNotEmpty && !low.contains(glob)) continue;
    final isTex = low.endsWith('.d3dtx'), isMesh = low.endsWith('.d3dmesh');
    if (!(isTex && what != 'mesh') && !(isMesh && what != 'tex')) continue;
    try {
      final f = MetaFile.parse(c.open(), reg);
      final o = f.root as MetaObject;
      if (isTex) {
        final layout = o['mTextureLayout'], fmt = o['mSurfaceFormat'] as int;
        final regions = (o.extra['regions'] as List).cast<List>();
        final faces = regions.map((r) => r[0]).toSet().length;
        final mc = regions.map((r) => r[2]).toSet();
        final w = o['mWidth'] as int, h = o['mHeight'] as int;
        final d = o['mDepth'], a = o['mArraySize'];
        final r0 = regions.last; // mip 0 is last (smallest first)
        final bpb = fmt == 0x40 ? 8 : (fmt == 0x42 ? 16 : 0);
        final plane = bpb > 0
            ? ((w + 3) ~/ 4) * ((h + 3) ~/ 4) * bpb
            : (r0[4] as int) * h;
        inc(
          'tex layout $layout fmt 0x${fmt.toRadixString(16)} depth $d array $a '
          'regions/mips ${regions.length}/${o['mNumMipLevels']} faces $faces '
          'mipCount$mc mip0 size/plane ${(r0[3] as int) ~/ plane} slicePitch/plane ${(r0[5] as int) / plane}',
          c.name,
        );
        if (o['mSwizzle'] case MetaObject s) {
          inc('tex swizzle ${s.fields.values.toList()}', c.name);
        }
        if ((o['mArrayFrameNames'] as List).isNotEmpty) {
          inc(
            'tex arrayFrameNames ${(o['mArrayFrameNames'] as List).length}',
            c.name,
          );
        }
        inc(
          'tex alphaMode ${o['mAlphaMode']} colorMode ${o['mColorMode']}',
          c.name,
        );
      } else {
        final md = o.extra['meshData'] as MetaObject;
        inc(
          'mesh version ${o['mVersion']} flags 0x${(md['mFlags'] as int).toRadixString(16)} lods ${(md['mLODs'] as List).length} states ${(md.extra['vertexStates'] as List).length}',
          c.name,
        );
        for (final (set, _)
            in (md.extra['texCoordTransforms'] as List)
                .cast<(int, MetaObject)>()) {
          inc('mesh uv transform set $set', c.name);
        }
        for (final vs
            in (md.extra['vertexStates'] as List).cast<MetaObject>()) {
          final attrs = (vs.extra['attributes'] as List).cast<List>();
          for (final a in attrs) {
            inc(
              'mesh attr sem ${a[0]} fmt ${a[1]} set ${a[2]} buf ${a[3]}',
              c.name,
            );
          }
          for (final b
              in (vs.extra['indexBuffers'] as List).cast<MetaObject>()) {
            inc(
              'mesh ib fmt ${b['mBufferFormat']} usage ${b['mBufferUsage']} res ${b['mResourceUsage']} stride ${b['mStride']}',
              c.name,
            );
          }
          for (final b
              in (vs.extra['vertexBuffers'] as List).cast<MetaObject>()) {
            inc(
              'mesh vb fmt ${b['mBufferFormat']} usage ${b['mBufferUsage']} res ${b['mResourceUsage']}',
              c.name,
            );
          }
          inc(
            'mesh vs ib ${vs['mIndexBufferCount']} vb ${vs['mVertexBufferCount']} perInst ${vs['mVertexCountPerInstance']}',
            c.name,
          );
        }
        for (final lod in (md['mLODs'] as List).cast<MetaObject>()) {
          inc(
            'mesh lod bones ${(lod['mBones'] as List).isEmpty ? 0 : '>0'} batches ${(lod['mBatches[0]'] as List).length > 0 ? '>0' : 0}/${(lod['mBatches[1]'] as List).length > 0 ? '>0' : 0}',
            c.name,
          );
          for (final b in [
            ...(lod['mBatches[0]'] as List),
            ...(lod['mBatches[1]'] as List),
          ].cast<MetaObject>()) {
            inc(
              'mesh batch usage 0x${(b['mBatchUsage'] as int).toRadixString(16)} base ${b['mBaseIndex']} texIdx ${(b['mTextureIndices'] as List).length}',
              c.name,
            );
          }
        }
        for (final (_, type, v)
            in (o.extra['internalResources'] as List)
                .cast<(MetaSymbol, String, Object?)>()) {
          inc('mesh resource $type', c.name);
          if (v is MetaPropertySet) {
            for (final g in v.groups) {
              inc('mesh prop type ${g.typeName}', c.name);
            }
          }
        }
        inc(
          'mesh overrides ${(md['mMaterialOverrides'] as List).length} local ${(md['mLocalTransforms'] as List).length} textures ${(md['mTextures'] as List).length}',
          c.name,
        );
      }
    } catch (e) {
      fail++;
      inc('error ${'$e'.split('\n').first}', c.name);
    }
  }
  vfs.close();
  print('failed $fail');
  for (final k in count.keys.toList()..sort()) {
    print('${count[k]!.toString().padLeft(6)}  $k   e.g. ${example[k]}');
  }
}
