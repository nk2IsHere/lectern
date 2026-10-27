// P23: the mcsm6 engine's capabilities; none here.
part of '_gpu.dart';

final int mcsmEngineFeatures = 0;
String? get mcsmBackend => null;
bool get mcsmMixedColorAttachmentFormats => false;
bool get mcsmColorWriteMask => false;
void mcsmSetColorWriteMask(
  RenderPass pass,
  int mask, {
  int colorAttachmentIndex = 0,
}) => throw UnsupportedError('mcsmSetColorWriteMask needs the mcsm6 engine');

bool get mcsmRetainedDraws => false;

base class McsmDrawList {
  McsmDrawList() {
    throw UnsupportedError('McsmDrawList needs the mcsm6 engine');
  }
  int get length => 0;
  void clear() {}
}

void mcsmBeginRecording(RenderPass pass, McsmDrawList list) =>
    throw UnsupportedError('needs the mcsm6 engine');
void mcsmEndRecording(RenderPass pass) =>
    throw UnsupportedError('needs the mcsm6 engine');
bool mcsmReplay(
  RenderPass pass,
  McsmDrawList list,
  Int32List indices,
  int count,
) => throw UnsupportedError('needs the mcsm6 engine');

bool get mcsmDirectTextureWrites => false;
bool mcsmWriteTextureDirect(Texture texture, ByteData bytes, {int slice = 0}) =>
    false;
bool get mcsmPassesPerCommandBuffer => false;
bool get mcsmViewportArrays => false;

bool get mcsmMultipleColorAttachments => false;

bool get mcsmUniformArraysInBlocks => false;
bool get mcsmFirstInstanceDraws => false;
bool mcsmSetViewports(
  RenderPass pass,
  List<Viewport> viewports, {
  List<Scissor>? scissors,
}) => false;
