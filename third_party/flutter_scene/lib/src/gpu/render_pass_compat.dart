import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;
import 'package:flutter_scene/src/render/draw_recorder.dart';
import 'package:flutter_scene/src/render/pipeline_stalls.dart';
import 'package:flutter_scene/src/render/render_stats.dart';

// mcsm P32: every backend this package builds for (flutter_gpu at Flutter
// 3.47, the web facade, the stub) has these signatures, so the calls are
// direct; the dynamic calls with a NoSuchMethodError fallback (for older
// flutter_gpu versions) cost a dynamic dispatch on every draw.
void bindVertexBufferCompat(
  gpu.RenderPass pass,
  gpu.BufferView bufferView,
  int vertexCount, {
  int slot = 0,
}) {
  pass.bindVertexBuffer(bufferView, slot: slot);
}

void bindIndexBufferCompat(
  gpu.RenderPass pass,
  gpu.BufferView bufferView,
  gpu.IndexType indexType,
  int indexCount,
) {
  pass.bindIndexBuffer(bufferView, indexType);
}

// Every engine draw funnels through these two, so the frame counters are
// kept here rather than in each encoder.
void _countDraw(int vertexCount, int instanceCount, {required bool indexed}) {
  activeRenderCounters.draws++;
  activeRenderCounters.instances += instanceCount;
  activeRenderCounters.vertices += vertexCount * instanceCount;
  activeDrawRecorder?.onDraw(vertexCount, instanceCount, indexed: indexed);
}

void drawCompat(gpu.RenderPass pass, int vertexCount, {int instanceCount = 1}) {
  _countDraw(vertexCount, instanceCount, indexed: false);
  // mcsm P5: a first-use pipeline compile blocks the draw call.
  if (PipelineStalls.track) {
    PipelineStalls.beginDraw();
    _draw(pass, vertexCount, instanceCount);
    PipelineStalls.endDraw();
    return;
  }
  _draw(pass, vertexCount, instanceCount);
}

void _draw(gpu.RenderPass pass, int vertexCount, int instanceCount) {
  pass.draw(vertexCount, instanceCount: instanceCount);
}

void drawIndexedCompat(
  gpu.RenderPass pass,
  int indexCount, {
  int instanceCount = 1,
}) {
  _countDraw(indexCount, instanceCount, indexed: true);
  // mcsm P5.
  if (PipelineStalls.track) {
    PipelineStalls.beginDraw();
    _drawIndexed(pass, indexCount, instanceCount);
    PipelineStalls.endDraw();
    return;
  }
  _drawIndexed(pass, indexCount, instanceCount);
}

void _drawIndexed(gpu.RenderPass pass, int indexCount, int instanceCount) {
  pass.drawIndexed(indexCount, instanceCount: instanceCount);
}
