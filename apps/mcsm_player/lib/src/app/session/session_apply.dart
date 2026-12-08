// The cursor's textures.
part of 'session.dart';

extension _SessionApply on Session {
  ui.Image? _cursorImage(String stem) {
    if (_cursorImages.containsKey(stem)) return _cursorImages[stem];
    _cursorLoad(stem);
    return null;
  }

  /// Reads the cursor texture [stem] once; completes when it is read.
  Future<void> _cursorLoad(String stem) => _cursorLoading[stem] ??= () async {
    ui.Image? image;
    final f = sliceGameFile(_args.slice, texturePath(stem));
    if (f != null) {
      image = await decodeTextureImage(f);
    } else {
      _uiNote('cursor texture $stem: not in the slice');
    }
    _cursorImages[stem] = image;
  }();
}
