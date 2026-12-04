// Minecraft2.exe's BufferMeshBatch, as the slice's buffers.glsl lays it out.
uniform BufferMeshBatch {
  uint sMeshBatchIndex;
  uint sMeshBatchStartIndex;
  uint sMeshBatchNumPrimitives;
  uint sMeshBatchAdjacencyStartIndex;
} MeshBatch;
