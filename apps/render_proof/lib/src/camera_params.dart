import 'package:vector_math/vector_math.dart';

class TelltaleCamera {
  TelltaleCamera(this.eye, this.target, this.up, this.fovDegrees);
  final Vector3 eye, target, up;
  final double fovDegrees;
}

/// A Telltale camera agent's view from its world matrix in the `.fscene` frame: it
/// looks along local −Z with local +Y up (docs/formats/visual.md "Cameras"). FOV is
/// `Field of View` × `Field of View Scale`, in degrees, taken as vertical (unproven).
TelltaleCamera telltaleCamera(
  Matrix4 world, {
  double? fieldOfView,
  double fieldOfViewScale = 1,
}) {
  if (fieldOfView == null) throw StateError('camera has no Field of View');
  final eye = world.getTranslation();
  final forward = (world.transformed3(Vector3(0, 0, -1)) - eye)..normalize();
  final up = (world.transformed3(Vector3(0, 1, 0)) - eye)..normalize();
  return TelltaleCamera(eye, eye + forward, up, fieldOfView * fieldOfViewScale);
}
