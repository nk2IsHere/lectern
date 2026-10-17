import 'package:scene/scene.dart';

String dirOf(String path) {
  final slash = path.lastIndexOf(_sep);
  return slash < 0 ? '.' : path.substring(0, slash);
}

/// Either separator: Windows paths can carry backslashes.
final _sep = RegExp(r'[/\\]');

/// A Windows drive root (`C:`), which a joined path keeps instead of a
/// leading '/'.
final _drive = RegExp(r'^[A-Za-z]:$');

/// Joins [rel] onto [dir], resolving `.` and `..`. An absolute [rel] wins.
/// The result uses '/' (Windows takes it too).
String joinPath(String dir, String rel) {
  if (rel.startsWith('/') || _drive.hasMatch(rel.split(_sep).first)) {
    return rel.replaceAll('\\', '/');
  }
  final out = <String>[];
  for (final s in [...dir.split(_sep), ...rel.split(_sep)]) {
    if (s.isEmpty || s == '.') continue;
    if (s == '..') {
      if (out.isNotEmpty) out.removeLast();
      continue;
    }
    out.add(s);
  }
  if (out.isNotEmpty && _drive.hasMatch(out.first)) return out.join('/');
  return '/${out.join('/')}';
}

/// Our GLBs name textures by URI relative to the GLB (`../textures/x.png`); the
/// realizer loads keys through an AssetBundle. Make each key absolute against [dir]
/// (the GLB's directory). Returns how many textures were rewritten.
int rebaseTextureKeys(SceneDocument doc, String dir) {
  var n = 0;
  for (final e in doc.resources.entries.toList()) {
    final r = e.value;
    if (r is TextureResource && r.asset != null) {
      doc.resources[e.key] = TextureResource(
        r.id,
        asset: AssetRef(joinPath(dir, r.asset!.key)),
        content: r.content,
        unknown: r.unknown,
      );
      n++;
    }
  }
  return n;
}
