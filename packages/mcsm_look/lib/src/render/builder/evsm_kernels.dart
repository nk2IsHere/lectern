import 'package:prismarine_frame/prismarine_frame.dart' show programFormId;

/// The app's kernels of Minecraft2.exe's moment blurs,
/// CS_EnvLightMakeEVSM_Blur0 and Blur1 to Blur4 in rows and columns, by
/// their forms. [resolution] is 0, 1 or 2 for a map 1,024, 504 or 244
/// texels wide.
abstract final class EvsmKernels {
  /// The moments of a map as they are (Blur0), from two depth targets with
  /// [input2x] and into a texture array with [array].
  static String moments({bool input2x = false, bool array = false}) =>
      _moments[(input2x ? 2 : 0) + (array ? 1 : 0)];

  /// The moments of a map blurred along its rows by [radius] taps, 1 to 4,
  /// from a cascade map with [sdsm].
  static String rows(
    int radius, {
    bool sdsm = false,
    bool input2x = false,
    int resolution = 0,
  }) => _rows[_index(radius, sdsm, input2x, resolution)];

  /// A moment map blurred along its columns by [radius] taps, 1 to 4.
  static String columns(
    int radius, {
    bool sdsm = false,
    bool array = false,
    int resolution = 0,
  }) => _columns[_index(radius, sdsm, array, resolution)];

  /// The uniform blocks of [moments].
  static const momentBlocks = ['BufferCamera', 'BufferSimple'];

  /// The uniform blocks of [rows], by [sdsm].
  static List<String> rowBlocks(bool sdsm) => sdsm
      ? momentBlocks
      : const ['BufferCamera', 'BufferSimple', 'BufferShadow'];

  /// The uniform blocks of [columns], by [sdsm].
  static List<String> columnBlocks(bool sdsm) =>
      sdsm ? momentBlocks : const ['BufferCamera', 'BufferShadow'];

  static int _index(int radius, bool a, bool b, int resolution) {
    RangeError.checkValueInInterval(radius, 1, 4, 'radius');
    RangeError.checkValueInInterval(resolution, 0, 2, 'resolution');
    return (((radius - 1) * 2 + (a ? 1 : 0)) * 2 + (b ? 1 : 0)) * 3 +
        resolution;
  }

  static final _moments = [
    for (final input2x in const [0, 1])
      for (final array in const [0, 1])
        programFormId('compute/evsm_moments.comp', [
          ('INPUT_2X', input2x),
          ('ARRAY', array),
        ]),
  ];

  static List<String> _blurs(String id, String second) => [
    for (var radius = 1; radius <= 4; radius++)
      for (final sdsm in const [0, 1])
        for (final b in const [0, 1])
          for (var resolution = 0; resolution < 3; resolution++)
            programFormId(id, [
              ('RADIUS', radius),
              ('SDSM', sdsm),
              (second, b),
              ('RESOLUTION', resolution),
            ]),
  ];

  static final _rows = _blurs('compute/evsm_rows.comp', 'INPUT_2X');
  static final _columns = _blurs('compute/evsm_columns.comp', 'ARRAY');
}
