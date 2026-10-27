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
    // mcsm P36: a place in the frame's joint pool too, for the passes that
    // draw several skins in one instanced draw.
    if (JointPool.enabled) {
      final pool = JointPool.instance..beginUse();
      if (_poolGeneration == pool.generation && _poolBase >= 0) {
        // This frame's pose goes into the same place (nothing read it yet).
        _poolFlushed = false;
      } else {
        final base = pool.claim(joints.length);
        _poolBase = base;
        _poolGeneration = pool.generation;
        _poolFlushed = false;
      }
    } else {
      _poolBase = -1;
    }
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
    if (!_uploadPending) {
      _flushPool();
      return;
    }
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
    _flushPool();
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

  // mcsm P36: this frame's matrix base in the joint pool (-1: the skin's own
  // texture), the pool generation it was claimed in, and whether its
  // matrices were written there.
  int _poolBase = -1;
  int _poolGeneration = -1;
  bool _poolFlushed = false;

  /// This skin's first matrix in the joint pool's current slot this frame,
  /// or -1 (no pool, or it didn't fit) (mcsm P36).
  int get poolBase =>
      _poolBase >= 0 && _poolGeneration == JointPool.instance.generation
      ? _poolBase
      : -1;

  /// This frame's matrices (computed by [flushJointsUpload]) into the pool,
  /// once.
  void _flushPool() {
    if (_poolBase < 0 || _poolFlushed) return;
    final m = _jointMatrixFloats;
    if (m == null) return;
    _poolFlushed = true;
    JointPool.instance.write(m, joints.length, _poolBase, _poolGeneration);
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
    _regions.add(null);
    batchedWrites++;
    _offsets.add(_used);
    _used += length;
  }

  /// Queues texel rows [row, row + rows) of [texture] (full width), taken
  /// from [floats] (the whole texture's texels) (mcsm P36).
  void addRows(gpu.Texture texture, Float32List floats, int row, int rows) {
    final rowBytes = texture.width * 16;
    final length = rowBytes * rows;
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
      floats.buffer.asUint8List(floats.offsetInBytes + row * rowBytes, length),
    );
    _textures.add(texture);
    _regions.add((row, rows));
    batchedWrites++;
    _offsets.add(_used);
    _used += length;
  }

  // Per queued texture: the rows it covers, or null for the whole texture.
  final List<(int, int)?> _regions = [];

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
        switch (_regions[i]) {
          null => gpu.TextureRegion(_textures[i]),
          (final row, final rows) => gpu.TextureRegion(
            _textures[i],
            y: row,
            width: _textures[i].width,
            height: rows,
          ),
        },
      );
    }
    _textures.clear();
    _regions.clear();
    _offsets.clear();
    _used = 0;
    commands.submit();
  }
}

/// mcsm P36: the frame's joint pool. Every skin's joint matrices for a frame
/// go into one square RGBA32F texture (a ring of [ringSize], so a slot the
/// GPU may still read isn't rewritten), each skin from the matrix base it
/// claimed when it took its frame slot ([Skin.getJointsTexture], the scene's
/// pre-pass). Skinned draws then differ only by that base (FrameInfo's
/// `joint_base`, or per instance), so draws of one skinned mesh for several
/// agents can share one instanced draw.
///
/// A skin's matrices are still computed only when a pass first binds it
/// (P4), straight into its slot's CPU copy; the rows written since the last
/// submission go to the GPU just before the next one: a slot's first upload
/// as a direct write when no submitted work still reads it (mcsm7, as P33),
/// later ones as a blit of the rows written (P27's batch, sent at once).
/// Each joint is the same matrix in the same 4 texels a skin's own texture
/// held, read at texel centres, so the bits drawn are the same.
///
/// A new slot starts with the first claim after the current one went to the
/// GPU. A skin the slot can't hold keeps its own texture for that frame, and
/// the pool grows for the next.
final class JointPool {
  JointPool._() {
    // P27's batch registers its own listener when first made; made here, not
    // inside a submission's listener loop.
    JointUploads.instance;
    rendererSubmissions.addBeforeSubmitListener(_upload);
  }

  /// Whether skins use the pool (the player turns it on; off, each skin has
  /// its own texture ring as before). The velocity pass reads a skin's
  /// previous texture, which the pool doesn't keep: leave it off with
  /// object-motion TAA.
  static bool enabled = false;

  static final JointPool instance = JointPool._();
  static const int ringSize = 3;

  /// The current slot's edge in texels (a power of two; edge²/4 matrices).
  int get edge => _edges[_cursor];
  int _wantEdge = 256;

  /// Bumped whenever claims start in a new slot.
  int get generation => _generation;
  int _generation = 0;

  final List<gpu.Texture?> _ring = List.filled(ringSize, null);
  final List<Float32List?> _cpu = List.filled(ringSize, null);
  final List<int> _edges = List.filled(ringSize, 256);
  final List<int> _readThrough = List.filled(ringSize, 0);
  final List<bool> _uploaded = List.filled(ringSize, false);
  // Per slot, the matrices written since its last upload: [lo, hi).
  final List<int> _dirtyLo = List.filled(ringSize, 1 << 30);
  final List<int> _dirtyHi = List.filled(ringSize, 0);
  int _cursor = 0;
  int _used = 0;
  bool _sent = false;

  /// Claims, direct writes, row uploads, frames a skin didn't fit, and
  /// skins written after their slot was reused (none expected) since start.
  int claims = 0, directWrites = 0, rowUploads = 0, overflows = 0, stale = 0;

  /// The current slot's CPU copy (tests).
  @visibleForTesting
  Float32List? get debugSlotFloats => _cpu[_cursor];

  /// Ends the current slot as a submission would after uploading it (tests).
  @visibleForTesting
  void debugUpload() {
    _upload(rendererSubmissions.latestSubmission + 1);
    if (_used > 0) _sent = true;
  }

  /// Starts over at 256² with nothing claimed (tests).
  @visibleForTesting
  void debugReset() {
    _wantEdge = 256;
    _advance();
  }

  /// The current slot's texture.
  gpu.Texture get texture {
    final t = _ring[_cursor];
    if (t != null && t.width == _edges[_cursor]) return t;
    final e = _edges[_cursor];
    _cpu[_cursor] = Float32List(e * e * 4);
    return _ring[_cursor] = gpu.gpuContext.createTexture(
      gpu.StorageMode.hostVisible,
      e,
      e,
      format: gpu.PixelFormat.r32g32b32a32Float,
    );
  }

  /// The first matrix of [count] for this frame, or -1 when the slot can't
  /// hold them (the pool grows for the next frame).
  /// Starts a new slot if the current one went to the GPU (a skin taking
  /// its frame slot calls it first).
  void beginUse() {
    if (_sent) _advance();
  }

  int claim(int count) {
    if (_sent) _advance();
    final e = _edges[_cursor];
    if (_used + count > e * e ~/ 4) {
      overflows++;
      while ((_wantEdge * _wantEdge) ~/ 4 < _used + count) {
        _wantEdge *= 2;
      }
      return -1;
    }
    texture; // the slot's texture and CPU copy at its size
    final base = _used;
    _used += count;
    claims++;
    return base;
  }

  void _advance() {
    _readThrough[_cursor] = rendererSubmissions.latestSubmission;
    _cursor = (_cursor + 1) % ringSize;
    _edges[_cursor] = _wantEdge;
    _uploaded[_cursor] = false;
    _dirtyLo[_cursor] = 1 << 30;
    _dirtyHi[_cursor] = 0;
    _used = 0;
    _sent = false;
    _generation++;
  }

  /// Copies [count] matrices from [matrices] to [base], claimed in
  /// [generation].
  void write(Float32List matrices, int count, int base, int generation) {
    final back = _generation - generation;
    if (back >= ringSize) stale++;
    final slot = (_cursor - (back % ringSize) + ringSize) % ringSize;
    _cpu[slot]!.setRange(base * 16, (base + count) * 16, matrices);
    final end = base + count;
    if (base < _dirtyLo[slot]) _dirtyLo[slot] = base;
    if (end > _dirtyHi[slot]) _dirtyHi[slot] = end;
  }

  void _upload(int submission) {
    var queued = false;
    for (var k = 0; k < ringSize; k++) {
      final lo = _dirtyLo[k], hi = _dirtyHi[k];
      if (hi <= lo) continue;
      final texture = _ring[k]!;
      final cpu = _cpu[k]!;
      if (!_uploaded[k] &&
          gpu.mcsmDirectTextureWrites &&
          _readThrough[k] <= rendererSubmissions.completedThrough &&
          gpu.mcsmWriteTextureDirect(texture, ByteData.sublistView(cpu))) {
        directWrites++;
      } else {
        // Whole rows: 4 texels a matrix, edge texels a row.
        final perRow = _edges[k] ~/ 4;
        final row = lo ~/ perRow;
        final rows = (hi + perRow - 1) ~/ perRow - row;
        JointUploads.instance.addRows(texture, cpu, row, rows);
        rowUploads++;
        queued = true;
      }
      _uploaded[k] = true;
      _dirtyLo[k] = 1 << 30;
      _dirtyHi[k] = 0;
      if (k == _cursor) {
        _sent = true;
      } else {
        // A slot left behind is read by this submission too.
        _readThrough[k] = submission;
      }
    }
    // Sent now, ahead of the submission that reads them (its own listener
    // may have run already).
    if (queued) JointUploads.instance.flush();
  }
}
