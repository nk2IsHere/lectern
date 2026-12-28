// Previews of the game's saves for the menu's Save Files. A preview is a
// 480 by 270 PNG of the 3D picture without the UI, in the store's
// `previews/` beside the save's bundle. The game's own save thumbnails are
// chapter art [SRC Menu_Saves.lua of both seasons], so the UI stays out.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:mcsm_game/mcsm_game.dart' show UserStore, keepPreview;
import 'package:mcsm_paths/mcsm_paths.dart' show replaceFile;

import '../platform/viewport.dart';
import '../realtime/frame_log.dart';
import 'session.dart';

const previewWidth = 480;
const previewHeight = 270;

/// True when the store [store] holds a preview of [bundle] at least as new
/// as the bundle. A bundle that a player without previews saved again has
/// an older preview.
bool previewFresh(String store, String bundle) {
  final preview = File(UserStore.previewPath(store, bundle)).statSync();
  if (preview.type == FileSystemEntityType.notFound) return false;
  final saved = File(UserStore.bundlePath(store, bundle)).statSync();
  return saved.type == FileSystemEntityType.notFound ||
      !preview.modified.isBefore(saved.modified);
}

/// Scales the middle 16:9 of [screen] in [source] to a preview.
ui.Image previewImage(ui.Image source, ui.Rect screen) {
  const aspect = previewWidth / previewHeight;
  var r = screen;
  if (r.width > r.height * aspect) {
    final w = r.height * aspect;
    r = ui.Rect.fromLTWH(r.left + (r.width - w) / 2, r.top, w, r.height);
  } else {
    final h = r.width / aspect;
    r = ui.Rect.fromLTWH(r.left, r.top + (r.height - h) / 2, r.width, h);
  }
  final recorder = ui.PictureRecorder();
  // The 3D picture's alpha is not one everywhere. The window shows it over
  // black. The preview does the same.
  ui.Canvas(recorder)
    ..drawColor(const ui.Color(0xFF000000), ui.BlendMode.src)
    ..drawImageRect(
      source,
      r,
      const ui.Rect.fromLTWH(0, 0, 480, 270),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
  final picture = recorder.endRecording();
  final image = picture.toImageSync(previewWidth, previewHeight);
  picture.dispose();
  return image;
}

/// The game's screen inside [image], a picture of [s]'s window.
ui.Rect gameScreenOf(Session s, ui.Image image) => screenRect(
  ui.Size(image.width.toDouble(), image.height.toDouble()),
  1,
  aspect: s.view.aspect,
  force: s.view.forceAspect,
);

/// Returns the mean luminance of [image] from 0 to 1, or null when its
/// pixels cannot be read. Every fourth pixel is read.
Future<double?> previewLuma(ui.Image image) async {
  final data = await image.toByteData();
  if (data == null) return null;
  final b = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  var sum = 0, n = 0;
  for (var i = 0; i + 2 < b.length; i += 16) {
    sum += b[i] * 2126 + b[i + 1] * 7152 + b[i + 2] * 722;
    n++;
  }
  return n == 0 ? null : sum / (n * 255 * 10000);
}

/// Writes [image] as a PNG to [path]. The PNG is encoded off the UI thread.
Future<void> writePreview(ui.Image image, String path) async {
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  if (png == null) return;
  final tmp = File('$path.tmp');
  await tmp.parent.create(recursive: true);
  await tmp.writeAsBytes(
    png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
  );
  replaceFile(tmp.path, path);
}

/// Gives the kept copy of the save whose preview is at [path] the same one.
void _keep(String path) {
  final f = File(path);
  final bundle = f.uri.pathSegments.last.replaceFirst(RegExp(r'\.png$'), '');
  keepPreview(f.parent.parent.path, bundle, path);
}

/// Picks the sample of a picture over time that a preview shows. The pick is
/// the first sample that is not dark and has kept its brightness since the
/// sample before, which passes over a fade from or to black.
final class PreviewPick {
  double? _last;

  /// The darkest picture a preview shows, as a mean luminance.
  static const dark = 0.04;

  /// Returns true when the sample of mean luminance [luma] is the pick.
  bool offer(double luma) {
    final last = _last;
    _last = luma;
    return luma >= dark && last != null && (luma - last).abs() < 0.02;
  }
}

/// Takes the previews of the saves that a running game makes. The 3D
/// picture of the save's frame and of the next ones is sampled four times a
/// second, for at most [_longestMs], until [PreviewPick] picks one. A save
/// that only dark pictures follow keeps the brightest sample, or no preview.
final class SavePreviewShots {
  SavePreviewShots({this.log});

  final void Function(String)? log;

  final _paths = <String>[];
  var _after = 0;
  var _busy = false;
  var _nextMs = 0;
  var _pick = PreviewPick();
  final _clock = Stopwatch();
  ui.Image? _best;
  var _bestLuma = 0.0;

  /// The longest sample's time on the UI thread, for the log.
  var _longestSampleUs = 0;

  static const _longestMs = 10000;

  /// A save waits for its preview.
  bool get waiting => _paths.isNotEmpty;

  /// Reads the saves of [s]'s last frames and samples the picture painted.
  /// Called after a paint of the 3D view.
  void painted(Session s) {
    if (s.view.savePreviews.isNotEmpty) _ask(s);
    if (_paths.isNotEmpty && !_busy) _sample(s);
  }

  // alloc-cold: a save of the game, a few per scene
  void _ask(Session s) {
    if (_paths.isEmpty) {
      _pick = PreviewPick();
      _clock
        ..reset()
        ..start();
      _nextMs = 0;
    }
    FrameLog.shared?.note('save preview asked');
    _paths.addAll(s.view.savePreviews);
    s.view.savePreviews.clear();
    _after = s.view.frame;
  }

  // alloc-cold: a sample after a save, four a second for a few seconds
  void _sample(Session s) {
    final r = s.renderer;
    final presented = r?.runner.presented;
    if (r == null || presented == null) return;
    if (r.doneFrame < _after || _clock.elapsedMilliseconds < _nextMs) return;
    _nextMs = _clock.elapsedMilliseconds + 250;
    final start = _clock.elapsedMicroseconds;
    final source = presented.asImage();
    final image = previewImage(source, gameScreenOf(s, source));
    source.dispose();
    final took = _clock.elapsedMicroseconds - start;
    if (took > _longestSampleUs) _longestSampleUs = took;
    _busy = true;
    unawaited(_check(image));
  }

  Future<void> _check(ui.Image image) async {
    try {
      final luma = await previewLuma(image) ?? 0;
      final picked = _pick.offer(luma);
      if (!picked && luma > _bestLuma) {
        _best?.dispose();
        _best = image.clone();
        _bestLuma = luma;
      }
      final late = _clock.elapsedMilliseconds >= _longestMs;
      if (!picked && !late) return;
      final shown = picked ? image : _best;
      final paths = [..._paths];
      _paths.clear();
      if (shown != null && (picked || _bestLuma >= PreviewPick.dark)) {
        for (final p in paths) {
          await writePreview(shown, p);
          await Isolate.run(() => _keep(p));
        }
        FrameLog.shared?.note('save preview written');
        log?.call(
          'save preview: ${paths.join(', ')} '
          '(${_clock.elapsedMilliseconds} ms after the save, '
          'luminance ${(picked ? luma : _bestLuma).toStringAsFixed(2)}, '
          'samples at most ${_longestSampleUs / 1000} ms on the UI thread)',
        );
      } else {
        log?.call(
          'save preview: none of ${paths.join(', ')}, only dark frames',
        );
      }
      _best?.dispose();
      _best = null;
      _bestLuma = 0;
      _longestSampleUs = 0;
    } on Object catch (e) {
      log?.call('save preview: not written ($e)');
      _paths.clear();
    } finally {
      image.dispose();
      _busy = false;
    }
  }

  void dispose() {
    _best?.dispose();
    _best = null;
  }
}
