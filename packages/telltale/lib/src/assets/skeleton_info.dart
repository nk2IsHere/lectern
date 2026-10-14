import '../errors.dart';
import '../meta/meta_file.dart';
import '../meta/value.dart';

class Joint {
  Joint(
    this.name,
    this.parentName,
    this.parentIndex,
    this.localPos,
    this.localQuat,
    this.animTranslationScale, {
    this.resourceGroups = const {},
    this.mirrorBoneIndex = -1,
  });
  final int name, parentName, parentIndex;
  final List<double> localPos, localQuat;

  /// `mAnimTranslationScale`: shapes the per-bone animation rotation adjust.
  final List<double> animTranslationScale;

  /// `mResourceGroupMembership`: resource group (e.g. `AG_Face`) → weight; chore
  /// resources mask bones by group (research/2026-10-10/sp3/REPORT-chores.md §7).
  final Map<String, double> resourceGroups;

  /// `mMirrorBoneIndex`: the joint a mirrored animation writes this joint's
  /// value to (−1: none in this skeleton). Mirrored chore resources map each
  /// animated bone through it (GameApp.exe 0x83c200, 0x843600: Entry +0x20,
  /// stride 0xe8). Every S1 index names `mMirrorBoneName`'s joint, centre
  /// bones map to themselves, and pairs are symmetric [LOCAL: 314 skeletons].
  final int mirrorBoneIndex;
}

/// Skeleton (S1 faa1dab0 / S2 5d2bab5b) — rest pose local T·R per joint.
class SkeletonInfo {
  SkeletonInfo._(this.joints) {
    for (var i = 0; i < joints.length; i++) {
      _index[joints[i].name] = i;
    }
  }

  factory SkeletonInfo.fromMeta(MetaFile f) {
    final o = f.root as MetaObject;
    if (o.type != 'Skeleton') {
      throw TelltaleFormatError('not a Skeleton (${o.type})');
    }
    return SkeletonInfo._([
      for (final e in (o['mEntries'] as List).cast<MetaObject>())
        Joint(
          (e['mJointName'] as MetaSymbol).crc,
          (e['mParentName'] as MetaSymbol).crc,
          e['mParentIndex'] as int,
          (e['mLocalPos'] as List).cast<double>(),
          (e['mLocalQuat'] as List).cast<double>(),
          (e['mAnimTranslationScale'] as List).cast<double>(),
          resourceGroups: {
            for (final (k, v)
                in (e['mResourceGroupMembership'] as MetaMap).entries)
              k as String: (v as num).toDouble(),
          },
          mirrorBoneIndex: e['mMirrorBoneIndex'] as int,
        ),
    ]);
  }

  final List<Joint> joints;
  final _index = <int, int>{};
  int? indexOf(int symbol) => _index[symbol];
}
