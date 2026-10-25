import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_scene/src/node.dart';
import 'package:vector_math/vector_math.dart';
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
import 'package:flutter_scene/src/render/frame_transients.dart';

int _getNextPowerOfTwoSize(int x) {
  if (x == 0) {
    return 1;
  }

  --x;

  x |= x >> 1;
  x |= x >> 2;
  x |= x >> 4;
  x |= x >> 8;
  x |= x >> 16;

  return x + 1;
}

/// The edge length of the square joints texture holding [jointCount] matrices.
///
/// One matrix spans four consecutive texels, and the vertex shader reads all
/// four from the same row, so the edge must be a multiple of four; the next
/// power of two at or above 4 satisfies both that and GPU sizing.
int _jointsTextureEdge(int jointCount) {
  // 1 matrix = 16 floats, 1 texel = 4 floats, so 4 texels per joint.
  final int requiredTexels = jointCount * 4;
  return max(4, _getNextPowerOfTwoSize(sqrt(requiredTexels).ceil()));
}

/// A skeletal binding used by skinned meshes for animation.
///
/// A `Skin` pairs an ordered list of [joints] (scene-graph [Node]s acting as
/// bones) with the [inverseBindMatrices] that transform a mesh from model
/// space into each joint's rest-pose local space. The vertex shader
/// combines these with the joints' current transforms to deform the mesh.
///
/// `Skin` instances are usually populated by an importer rather than
/// constructed directly. They are attached to the mesh-bearing [Node] via
/// [Node.skin].
/// {@category Geometry}
base class Skin {
  /// The bone nodes referenced by this skin, in shader-binding order.
  ///
  /// Entries may be `null` when [Node.clone] is unable to relocate a joint
  /// in the cloned subtree; the renderer treats null joints as identity
  /// transforms.
  final List<Node?> joints = [];

  /// The inverse bind matrix for each joint, transforming a vertex from
  /// model space into the joint's rest-pose local space.
  ///
  /// Parallel to [joints]: `inverseBindMatrices[i]` corresponds to
  /// `joints[i]`.
  final List<Matrix4> inverseBindMatrices = [];

  /// Ring of joints textures reused across frames by [getJointsTexture].
  ///
  /// Each frame writes the next slot so the GPU is never handed a texture
  /// it may still be sampling from a recent frame. The ring is allocated
  /// lazily and dropped if the joint count (and therefore the texture
  /// size) ever changes.
  static const int _jointsTextureRingSize = 3;
  final List<gpu.Texture?> _jointsTextureRing = List<gpu.Texture?>.filled(
    _jointsTextureRingSize,
    null,
  );
  int _jointsTextureRingCursor = 0;
  int _jointsTextureDimension = 0;

  // mcsm P33: per ring slot, the last submission that may read what it
  // holds (the newest submission when the ring moved past it). A slot whose
  // readers have all completed is written straight into its memory.
  final List<int> _slotReadThrough = List<int>.filled(
    _jointsTextureRingSize,
    0,
  );

  // Whether the current slot waits for this frame's matrices (computed and
  // uploaded by [flushJointsUpload]), and the reused staging floats.
  bool _uploadPending = false;
  Float32List? _jointMatrixFloats;
  static final Matrix4 _jointScratch = Matrix4.zero();

  /// Claims the next ring slot for the current frame and returns its square
  /// `RGBA32F` GPU texture. The joint matrices are computed and uploaded by
  /// [flushJointsUpload], which the render passes call before they first
  /// bind the texture (mcsm P4: a skin no pass draws this frame, an agent off
  /// screen, pays for neither; 0.24.3 computed every skin here, each frame),
  /// so a frame that draws nothing (one that re-presents its previous image)
  /// never pays for it either.
  ///
  /// Each joint occupies four texels (one matrix). The texture's edge
  /// length is rounded up to the next power of two, with a floor of four so
  /// a matrix never straddles a row; unused slots are initialized to identity.
  ///
  /// The companion [getTextureWidth] returns the same edge length so the
  /// vertex shader can index into the texture.
  gpu.Texture getJointsTexture() {
    final int dimensionSize = _jointsTextureEdge(joints.length);

    // Drop the ring if the texture size changed (joint count is fixed
    // after construction, so this normally never triggers).
    if (dimensionSize != _jointsTextureDimension) {
      _jointsTextureRing.fillRange(0, _jointsTextureRing.length, null);
      _jointsTextureDimension = dimensionSize;
      _jointMatrixFloats = null;
      _uploadPending = false;
    }

    // Advance to the next ring slot, allocating it on first use. A slot whose
    // upload never ran is reused, so the previous slot stays the last one the
    // GPU was given.
    if (!_uploadPending) {
      _slotReadThrough[_jointsTextureRingCursor] =
          rendererSubmissions.latestSubmission;
      _jointsTextureRingCursor =
          (_jointsTextureRingCursor + 1) % _jointsTextureRingSize;
    }
    final gpu.Texture texture = _jointsTextureRing[_jointsTextureRingCursor] ??=
        gpu.gpuContext.createTexture(
          gpu.StorageMode.hostVisible,
          dimensionSize,
          dimensionSize,
          format: gpu.PixelFormat.r32g32b32a32Float,
        );
    _uploadPending = true;
    return texture;
  }

  /// Computes this frame's joint matrices into the slot the last
  /// [getJointsTexture] claimed and uploads them, if not done yet.
  void flushJointsUpload() {
    if (!_uploadPending) return;
    _uploadPending = false;
    final dimensionSize = _jointsTextureDimension;
    // 64 bytes per matrix. 4 bytes per pixel.
    final floatCount = dimensionSize * dimensionSize * 4;
    var jointMatrixFloats = _jointMatrixFloats;
    if (jointMatrixFloats == null) {
      jointMatrixFloats = _jointMatrixFloats = Float32List(floatCount);
      // Identity in every slot; a null joint keeps it.
      for (int i = 0; i < floatCount; i += 16) {
        jointMatrixFloats[i] = 1.0;
        jointMatrixFloats[i + 5] = 1.0;
        jointMatrixFloats[i + 10] = 1.0;
        jointMatrixFloats[i + 15] = 1.0;
      }
    }

    for (int jointIndex = 0; jointIndex < joints.length; jointIndex++) {
      final Node? joint = joints[jointIndex];
      // A null joint (Node.clone couldn't relocate it) keeps the
      // pre-initialized identity slot.
      if (joint == null) continue;

      // glTF skinning: the joint matrix is the joint's full global
      // transform times its inverse bind matrix. globalTransform walks
      // every ancestor, so transforms on non-joint nodes between the
      // joints and the scene root (e.g. a skeleton root carrying the
      // model's Z-up-to-Y-up correction) are included, as is the
      // scene-root flip. The inverse bind matrix takes a vertex from
      // model space into the joint's rest-pose space; the global
      // transform then places it by the joint's current pose.
      //
      // The shader applies this matrix directly, so the mesh node's own
      // transform must not be applied again -- SkinnedGeometry.bind
      // passes an identity model transform.
      // (joint.globalTransform * inverseBind, without the two allocations.)
      final Matrix4 matrix = _jointScratch
        ..setFrom(joint.globalTransform)
        ..multiply(inverseBindMatrices[jointIndex]);
      final floatOffset = jointIndex * 16;
      jointMatrixFloats.setRange(floatOffset, floatOffset + 16, matrix.storage);
    }
    // On Vulkan an upload is a synchronous submit that waits for the GPU
    // backlog, so it runs only for skins a frame draws. mcsm P27: the
    // upload joins the submission's batch (one buffer, one blit pass, one
    // command buffer ahead of the pass that reads it) instead of a command
    // buffer of its own per skin.
    final texture = _jointsTextureRing[_jointsTextureRingCursor]!;
    // mcsm P33: on the mcsm7 engine, a slot no submitted work still reads is
    // written straight into its memory (no staging buffer, no command
    // buffer); else it joins the submission's batch.
    if (gpu.mcsmDirectTextureWrites &&
        _slotReadThrough[_jointsTextureRingCursor] <=
            rendererSubmissions.completedThrough &&
        gpu.mcsmWriteTextureDirect(
          texture,
          ByteData.sublistView(jointMatrixFloats),
        )) {
      JointUploads.instance.directWrites++;
      return;
    }
    JointUploads.instance.add(texture, jointMatrixFloats);
  }

  /// The joint matrices last computed by [flushJointsUpload] (tests).
  @visibleForTesting
  Float32List? get debugJointMatrices => _jointMatrixFloats;

  /// Whether the slot [getJointsTexture] claimed still waits for its
  /// matrices (tests).
  @visibleForTesting
  bool get debugUploadPending => _uploadPending;

  /// The edge length, in texels, of the joints texture produced by
  /// [getJointsTexture].
  int getTextureWidth() => _jointsTextureEdge(joints.length);

  /// The previous frame's joints texture from the ring, or the current texture
  /// on the first frame.
  gpu.Texture getPreviousJointsTexture() {
    final prevSlot =
        (_jointsTextureRingCursor - 1 + _jointsTextureRingSize) %
        _jointsTextureRingSize;
    return _jointsTextureRing[prevSlot] ??
        _jointsTextureRing[_jointsTextureRingCursor]!;
  }
}

/// mcsm P27: the frame's joint texture uploads, batched per submission.
///
/// `Texture.overwrite` stages its bytes in a new device buffer and records,
/// commits and wakes a command buffer of its own; with a hundred skinned
/// items drawn a frame that was ~1 ms of the UI thread (Ep103's lab: 5 % of
/// it), nearly all of it per-call overhead. Here each skin's matrices are
/// copied into one staging array as it is flushed, and just before the next
/// submission (every pass submits through [rendererSubmissions]) they go to
/// the GPU in one device buffer and one command buffer of buffer-to-texture
/// copies, which Flutter GPU encodes as one blit pass. That command buffer is
/// committed first, so the pass that reads the textures sees them, as it saw
/// each overwrite's before. The bytes and the textures are the same.
final class JointUploads {
  JointUploads._() {
    rendererSubmissions.addBeforeSubmitListener((_) => flush());
  }

  /// The process's batch.
  static final JointUploads instance = JointUploads._();

  /// Joint textures written directly (mcsm P33) and through the batch, since
  /// start (the run log).
  int directWrites = 0, batchedWrites = 0;

  Uint8List _bytes = Uint8List(64 * 1024);
  int _used = 0;
  final List<gpu.Texture> _textures = [];
  final List<int> _offsets = [];

  /// Whether uploads wait for the next submission (tests).
  @visibleForTesting
  bool get debugPending => _textures.isNotEmpty;

  /// Queues [floats] (the whole texture's texels) for [texture].
  void add(gpu.Texture texture, Float32List floats) {
    final int length = floats.lengthInBytes;
    if (_used + length > _bytes.length) {
      var size = _bytes.length * 2;
      while (size < _used + length) {
        size *= 2;
      }
      _bytes = Uint8List(size)..setRange(0, _used, _bytes);
    }
    _bytes.setRange(
      _used,
      _used + length,
      floats.buffer.asUint8List(floats.offsetInBytes, length),
    );
    _textures.add(texture);
    batchedWrites++;
    _offsets.add(_used);
    _used += length;
  }

  /// Uploads the queued textures (before a submission).
  void flush() {
    if (_textures.isEmpty) return;
    final staging = gpu.gpuContext.createDeviceBufferWithCopy(
      ByteData.sublistView(_bytes, 0, _used),
    );
    final commands = gpu.gpuContext.createCommandBuffer();
    for (var i = 0; i < _textures.length; i++) {
      final int end = i + 1 < _offsets.length ? _offsets[i + 1] : _used;
      commands.copyBufferToTexture(
        gpu.BufferView(
          staging,
          offsetInBytes: _offsets[i],
          lengthInBytes: end - _offsets[i],
        ),
        gpu.TextureRegion(_textures[i]),
      );
    }
    _textures.clear();
    _offsets.clear();
    _used = 0;
    commands.submit();
  }
}
