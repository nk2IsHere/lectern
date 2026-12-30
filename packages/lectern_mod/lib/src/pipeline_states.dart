/// The pipeline states that the scenes draw with under the look of a mod.
/// Lectern makes them ahead of play, those of the scene that comes next first.
final class PipelineStates {
  const PipelineStates(this.file, {this.off = const {}, this.reflections = 0});

  /// The list of the states in the mod's folder, which `pipeline_states.dart` of
  /// Lectern's tools writes.
  final String file;

  /// The options of the list that are off now. They choose the programs.
  final Set<String> off;

  /// The reflections that the look asks for, as its surfaces have them.
  final int reflections;

  Map<String, Object?> toJson() => {
    'file': file,
    'off': [...off],
    'reflections': reflections,
  };

  static PipelineStates fromJson(Map<String, Object?> j) => PipelineStates(
    j['file']! as String,
    off: {...(j['off']! as List).cast()},
    reflections: j['reflections']! as int,
  );
}
