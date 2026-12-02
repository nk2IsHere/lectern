// A prompt mesh in the look of another input, the body of the look's base
// mesh with its own letter or with the look's cells extruded as blocks in
// the letter's place. Each part keeps the texture name of the game's mesh
// part of the same role, which the game's chores show, hide, move and
// scale. It draws the base's picture or one made for the look.
import 'dart:typed_data';

import 'prompt_inputs.dart';
import 'ui_mesh.dart';

/// The role of a prompt mesh's part by its texture, the timed prompt's
/// flipbook, the body, the letter or the rest, such as the mouse's wheel
/// and the Shift key's arrow [LOCAL S2 ui_quicktimeEvent_prompt* meshes].
enum PromptRole { progress, fill, letter, extra }

PromptRole promptRoleOf(String? texture) {
  final t = texture?.toLowerCase() ?? '';
  if (t.contains('progress')) return PromptRole.progress;
  if (t.contains('fill')) return PromptRole.fill;
  if (t.contains('inner')) return PromptRole.letter;
  return PromptRole.extra;
}

/// A picture made for a look, the base's body texture [texture] of the
/// role [role] with the letter's marks of [old] taken out and those of the
/// cells [cells] drawn. [u] and [v] map the body's top face from the mesh's
/// x and y to the texture (a x + b y + c each).
final class PromptPicture {
  PromptPicture({
    required this.key,
    required this.texture,
    required this.role,
    required this.u,
    required this.v,
    required this.old,
    required this.cells,
    required this.keyCap,
  });

  final String key, texture;
  final PromptRole role;
  final List<double> u, v;

  /// The top faces of the base's letter, x and y three a face.
  final Float32List old;

  /// The look's cells, x0, y0, x1 and y1 each, in the mesh's units.
  final Float32List cells;

  /// The body is a key's, light with a softer cast shadow.
  final bool keyCap;
}

/// The mesh of [look] for the game's prompt mesh [game], from the look's
/// [base] mesh. [pictures] receives the pictures that the parts draw and
/// that must be made.
UiMesh promptMesh(
  UiMesh game,
  UiMesh base,
  PromptLook look,
  void Function(PromptPicture p) pictures,
) {
  String? nameOf(PromptRole r) {
    for (final p in game.parts) {
      if (promptRoleOf(p.texture) == r) return p.texture;
    }
    return null;
  }

  final rows = look.rows;
  UiMeshPart? letter;
  for (final p in base.parts) {
    if (promptRoleOf(p.texture) == PromptRole.letter) letter = p;
  }
  final cells = rows == null || letter == null
      ? null
      : _cells(rows, letter, base, wide: _hasExtra(base));
  // The letter's marks go out of the body's pictures, and the arrow's on
  // the wide key whose label also takes the arrow's place.
  final old = cells == null
      ? null
      : Float32List.fromList([
          for (final p in base.parts)
            if (promptRoleOf(p.texture)
                case PromptRole.letter || PromptRole.extra)
              ..._topFaces(p),
        ]);
  final parts = <UiMeshPart>[];
  for (final p in base.parts) {
    final role = promptRoleOf(p.texture);
    var name = nameOf(role);
    // A part that the game's mesh lacks shows and hides with the body, as
    // the mouse's wheel on a key's prompt.
    if (name == null && role != PromptRole.progress) {
      name = nameOf(PromptRole.fill);
    }
    if (name == null) continue;
    if (role == PromptRole.extra && cells != null) continue;
    if (role == PromptRole.letter) {
      parts.add(
        cells == null
            ? _renamed(p, name, look.stone ?? p.texture)
            : _blocks(cells, p, name, look.stone ?? p.texture!),
      );
      continue;
    }
    String? image = p.texture;
    if (cells != null && old != null && p.texture != null) {
      final key = 'prompt:${p.texture}:${look.id}';
      final (u, v) = _topMap(p);
      pictures(
        PromptPicture(
          key: key,
          texture: p.texture!,
          role: role,
          u: u,
          v: v,
          old: old,
          cells: cells,
          keyCap: look.base.toLowerCase().contains('keyboard'),
        ),
      );
      image = key;
    }
    parts.add(_renamed(p, name, image));
  }
  return UiMesh(
    parts,
    base.minX,
    base.minY,
    base.maxX,
    base.maxY,
    depth: base.depth,
  );
}

bool _hasExtra(UiMesh m) =>
    m.parts.any((p) => promptRoleOf(p.texture) == PromptRole.extra);

UiMeshPart _renamed(UiMeshPart p, String name, String? image) => UiMeshPart(
  name,
  p.positions,
  p.uvs,
  p.indices,
  solid: p.solid,
  faces: p.faces,
  image: image == name ? null : image,
);

/// The z of the lowest and the highest vertex of the faces of [p].
(double, double) _zRange(UiMeshPart p) {
  var lo = double.infinity, hi = -double.infinity;
  for (final i in p.faces) {
    final z = p.solid[i * 3 + 2];
    if (z < lo) lo = z;
    if (z > hi) hi = z;
  }
  return (lo, hi);
}

/// The faces of [p] whose three vertices are at its highest z.
List<int> _top(UiMeshPart p) {
  final (_, hi) = _zRange(p);
  final out = <int>[];
  for (var f = 0; f + 2 < p.faces.length; f += 3) {
    var on = true;
    for (var k = 0; k < 3; k++) {
      if ((p.solid[p.faces[f + k] * 3 + 2] - hi).abs() > 1e-4) on = false;
    }
    if (on) out.add(f);
  }
  return out;
}

Float32List _topFaces(UiMeshPart p) {
  final top = _top(p);
  final out = Float32List(top.length * 6);
  for (var i = 0; i < top.length; i++) {
    for (var k = 0; k < 3; k++) {
      final v = p.faces[top[i] + k];
      out[i * 6 + k * 2] = p.solid[v * 3];
      out[i * 6 + k * 2 + 1] = p.solid[v * 3 + 1];
    }
  }
  return out;
}

/// The map of the top face of [p] from x and y to u and v, fitted by least
/// squares over the top face's vertices.
(List<double>, List<double>) _topMap(UiMeshPart p) {
  final verts = <int>{for (final f in _top(p)) ...p.faces.sublist(f, f + 3)};
  // The normal equations of u = a x + b y + c, and of v.
  final m = List.filled(9, 0.0), bu = List.filled(3, 0.0);
  final bv = List.filled(3, 0.0);
  for (final i in verts) {
    final x = p.solid[i * 3], y = p.solid[i * 3 + 1];
    final r = [x, y, 1.0];
    for (var a = 0; a < 3; a++) {
      for (var b = 0; b < 3; b++) {
        m[a * 3 + b] += r[a] * r[b];
      }
      bu[a] += r[a] * p.uvs[i * 2];
      bv[a] += r[a] * p.uvs[i * 2 + 1];
    }
  }
  return (_solve(m, bu), _solve(m, bv));
}

List<double> _solve(List<double> m, List<double> b) {
  final a = [...m], r = [...b];
  for (var i = 0; i < 3; i++) {
    var p = i;
    for (var k = i + 1; k < 3; k++) {
      if (a[k * 3 + i].abs() > a[p * 3 + i].abs()) p = k;
    }
    for (var c = 0; c < 3; c++) {
      final t = a[i * 3 + c];
      a[i * 3 + c] = a[p * 3 + c];
      a[p * 3 + c] = t;
    }
    final t = r[i];
    r[i] = r[p];
    r[p] = t;
    final d = a[i * 3 + i];
    if (d.abs() < 1e-12) return const [0.0, 0.0, 0.0];
    for (var k = 0; k < 3; k++) {
      if (k == i) continue;
      final f = a[k * 3 + i] / d;
      for (var c = 0; c < 3; c++) {
        a[k * 3 + c] -= f * a[i * 3 + c];
      }
      r[k] -= f * r[i];
    }
  }
  return [for (var i = 0; i < 3; i++) r[i] / a[i * 3 + i]];
}

/// The cells of [rows] in the mesh's units, x0, y0, x1 and y1 each, as high
/// as the base's [letter] at most and as wide as 0.8 of its body, about the
/// letter's middle, or the body's middle for the [wide] key whose label
/// takes the place of its arrow too.
Float32List _cells(
  List<String> rows,
  UiMeshPart letter,
  UiMesh base, {
  required bool wide,
}) {
  var x0 = double.infinity, x1 = -double.infinity;
  var y0 = double.infinity, y1 = -double.infinity;
  for (final i in letter.faces) {
    final x = letter.solid[i * 3], y = letter.solid[i * 3 + 1];
    if (x < x0) x0 = x;
    if (x > x1) x1 = x;
    if (y < y0) y0 = y;
    if (y > y1) y1 = y;
  }
  final cols = rows.fold(0, (n, r) => r.length > n ? r.length : n);
  final h = (y1 - y0) / rows.length, w = 0.8 * base.width / cols;
  final cell = h < w ? h : w;
  final cx = wide ? (base.minX + base.maxX) / 2 : (x0 + x1) / 2;
  final cy = wide ? (base.minY + base.maxY) / 2 : (y0 + y1) / 2;
  final left = cx - cols * cell / 2, top = cy + rows.length * cell / 2;
  final out = <double>[];
  for (var j = 0; j < rows.length; j++) {
    for (var i = 0; i < rows[j].length; i++) {
      if (rows[j][i] != '#') continue;
      final x = left + i * cell, y = top - (j + 1) * cell;
      out.addAll([x, y, x + cell, y + cell]);
    }
  }
  return Float32List.fromList(out);
}

/// The [cells] extruded from the base [letter]'s lowest z to its highest,
/// their tops and the sides that no neighbour covers.
UiMeshPart _blocks(
  Float32List cells,
  UiMeshPart letter,
  String name,
  String stone,
) {
  final (zb, zt) = _zRange(letter);
  final pos = <double>[], uv = <double>[];
  final idx = <int>[];
  final on = <(int, int)>{};
  final n = cells.length ~/ 4;
  final cell = n == 0 ? 1.0 : cells[2] - cells[0];
  int key(double v) => (v / cell).round();
  for (var c = 0; c < n; c++) {
    on.add((key(cells[c * 4]), key(cells[c * 4 + 1])));
  }
  void quad(List<double> q, List<double> t) {
    final b = pos.length ~/ 3;
    pos.addAll(q);
    uv.addAll(t);
    idx.addAll([b, b + 1, b + 2, b, b + 2, b + 3]);
  }

  // The stone spans the shape's larger side once, its 16 blocks across a
  // letter's height as S2's letters take theirs [LOCAL S2
  // ui_quicktimeEvent_promptFacebuttonDown, its Inner part's coordinates].
  // The texture does not repeat.
  var gx0 = double.infinity, gy0 = double.infinity;
  var gx1 = -double.infinity, gy1 = -double.infinity;
  for (var c = 0; c < n; c++) {
    if (cells[c * 4] < gx0) gx0 = cells[c * 4];
    if (cells[c * 4 + 1] < gy0) gy0 = cells[c * 4 + 1];
    if (cells[c * 4 + 2] > gx1) gx1 = cells[c * 4 + 2];
    if (cells[c * 4 + 3] > gy1) gy1 = cells[c * 4 + 3];
  }
  final span = gx1 - gx0 > gy1 - gy0 ? gx1 - gx0 : gy1 - gy0;
  final k = span > 0 ? 1 / span : 1.0;
  double u(double x) => (x - gx0) * k;
  double v(double y) => (gy1 - y) * k;
  for (var c = 0; c < n; c++) {
    final x0 = cells[c * 4], y0 = cells[c * 4 + 1];
    final x1 = cells[c * 4 + 2], y1 = cells[c * 4 + 3];
    final (i, j) = (key(x0), key(y0));
    final d = (zt - zb) * k;
    if (!on.contains((i, j - 1))) {
      quad(
        [x0, y0, zb, x1, y0, zb, x1, y0, zt, x0, y0, zt],
        [u(x0), d, u(x1), d, u(x1), 0, u(x0), 0],
      );
    }
    if (!on.contains((i + 1, j))) {
      quad(
        [x1, y0, zb, x1, y1, zb, x1, y1, zt, x1, y0, zt],
        [v(y0), d, v(y1), d, v(y1), 0, v(y0), 0],
      );
    }
    if (!on.contains((i, j + 1))) {
      quad(
        [x1, y1, zb, x0, y1, zb, x0, y1, zt, x1, y1, zt],
        [u(x1), d, u(x0), d, u(x0), 0, u(x1), 0],
      );
    }
    if (!on.contains((i - 1, j))) {
      quad(
        [x0, y1, zb, x0, y0, zb, x0, y0, zt, x0, y1, zt],
        [v(y1), d, v(y0), d, v(y0), 0, v(y1), 0],
      );
    }
  }
  // Every top comes after every side. A turned prompt draws the faces in
  // this order, and no side then covers a top. The faces wind
  // counter-clockwise seen from +z, the UI camera's side.
  for (var c = 0; c < n; c++) {
    final x0 = cells[c * 4], y0 = cells[c * 4 + 1];
    final x1 = cells[c * 4 + 2], y1 = cells[c * 4 + 3];
    quad(
      [x0, y0, zt, x1, y0, zt, x1, y1, zt, x0, y1, zt],
      [u(x0), v(y0), u(x1), v(y0), u(x1), v(y1), u(x0), v(y1)],
    );
  }
  final solid = Float32List.fromList(pos);
  final faces = Uint16List.fromList(idx);
  final xy = Float32List(solid.length ~/ 3 * 2);
  for (var i = 0; i < xy.length ~/ 2; i++) {
    xy[i * 2] = solid[i * 3];
    xy[i * 2 + 1] = solid[i * 3 + 1];
  }
  return UiMeshPart(
    name,
    xy,
    Float32List.fromList(uv),
    uiMeshFacing(solid, faces),
    solid: solid,
    faces: faces,
    image: stone == name ? null : stone,
  );
}
