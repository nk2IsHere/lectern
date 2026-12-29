// The signs of the fight's screen as art of our own, a letter for each pixel.
import 'package:flutter/painting.dart';

/// A sign of square pixels.
final class PixelArt {
  const PixelArt(this.rows, this.colors);

  final List<String> rows;

  /// The color of each letter. A letter without one is clear.
  final Map<String, Color> colors;

  int get width => rows.first.length;
  int get height => rows.length;

  /// Draws the sign with pixels of [size] from [at]. [dark] draws its shape in
  /// one color instead.
  void paint(Canvas canvas, Offset at, double size, {Color? dark}) {
    final p = Paint()..isAntiAlias = false;
    for (var y = 0; y < rows.length; y++) {
      final row = rows[y];
      for (var x = 0; x < row.length;) {
        final c = colors[row[x]];
        var n = x + 1;
        while (n < row.length && row[n] == row[x]) {
          n++;
        }
        if (c != null) {
          p.color = row[x] == '#' ? c : dark ?? c;
          canvas.drawRect(
            Rect.fromLTWH(
              at.dx + x * size,
              at.dy + y * size,
              (n - x) * size,
              size,
            ),
            p,
          );
        }
        x = n;
      }
    }
  }
}

const _edge = Color(0xff1e1814);

const heartArt = PixelArt(
  ['.##.##.', '#rr#rr#', '#rwrrr#', '#rrrrr#', '.#rrr#.', '..#r#..', '...#...'],
  {'#': Color(0xff140a0a), 'r': Color(0xffdc1818), 'w': Color(0xffffc8c8)},
);

const swordArt = PixelArt(
  [
    '............##..',
    '...........#dd#.',
    '..........#ddl#.',
    '.........#ddl#..',
    '........#ddl#...',
    '.......#ddl#....',
    '..##..#ddl#.....',
    '..#d##ddl#......',
    '...#ddddl#......',
    '....#ddl#.......',
    '...#b#d##.......',
    '..#bb##dd#......',
    '.#bb#..##.......',
    '#bb#............',
    '#b#.............',
    '.#..............',
  ],
  {
    '#': _edge,
    'd': Color(0xff3cd6d0),
    'l': Color(0xffb4fffa),
    'b': Color(0xff7a542e),
  },
);

const shieldArt = PixelArt(
  [
    '................',
    '..############..',
    '..#gwwwbbwwwg#..',
    '..#gwwwbbwwwg#..',
    '..#gwwwbbwwwg#..',
    '..#gbbbssbbbg#..',
    '..#gwwssssdwg#..',
    '..#gwwssssdwg#..',
    '..#gwwwssdwwg#..',
    '..#gwwwbbwwwg#..',
    '..#gwwwbbwwwg#..',
    '...#gwwbbwwg#...',
    '...#gwwbbwwg#...',
    '....#ggggggg....',
    '.....######.....',
    '................',
  ],
  {
    '#': _edge,
    'g': Color(0xff8c8c94),
    'w': Color(0xff9a6a3a),
    'b': Color(0xff70481f),
    's': Color(0xffd0d0d8),
    'd': Color(0xff9a9aa4),
  },
);

const bowArt = PixelArt(
  [
    '......######....',
    '.....#bbbbbb##..',
    '......####bbb#..',
    '..........s#bb#.',
    '.........s.#bb#.',
    '........s...#b#.',
    '.......s....#b#.',
    '......s.....#b#.',
    '.....s......#b#.',
    '....s.......#b#.',
    '#..s.......#bb#.',
    'b#s.......#bb#..',
    'b#.......#bb#...',
    'bb#.####bbb#....',
    '#bbbbbbbb##.....',
    '.########.......',
  ],
  {'#': _edge, 'b': Color(0xff8a5a2c), 's': Color(0xffd8d8d8)},
);
