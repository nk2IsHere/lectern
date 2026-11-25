// The cursor's textures.
part of 'session.dart';

extension _SessionApply on Session {
  ui.Image? _cursorImage(String stem) {
    if (_cursorImages.containsKey(stem)) return _cursorImages[stem];
    if (_cursorLoading.add(stem)) {
      () async {
        ui.Image? image;
        final f = File(sliceFile(_args.slice, 'textures/$stem.png'));
        if (f.existsSync()) {
          final codec = await ui.instantiateImageCodec(await f.readAsBytes());
          image = (await codec.getNextFrame()).image;
        } else {
          _uiNote('cursor texture $stem: not in the slice');
        }
        _cursorImages[stem] = image;
      }();
    }
    return null;
  }
}
