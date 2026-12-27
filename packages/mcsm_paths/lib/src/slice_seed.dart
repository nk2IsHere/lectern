part of 'slice_files.dart';

/// A slice's overlays in a form that a job sends to a worker isolate. The
/// worker then reads the slice's files as the sender does, without reading
/// the overlays' metadata and the episode's asset list again. Make it on
/// the isolate that sends the job and call [adopt] first in the job.
final class SliceSeed {
  SliceSeed._(
    this.slice,
    this._dirs,
    this._places,
    this._hidden,
    this._only,
    this._modRoot,
    this._shippedMods,
    this._block,
    this._files,
    this._folders, {
    required bool viewed,
  }) : _viewed = viewed;

  /// The slice's own folder, as [SliceOverlays.of] keys it.
  final String slice;
  final List<String> _dirs;
  final List<int> _places;
  final List<List<String>?> _hidden, _only;

  /// The sender's [PlayerMods.root].
  final String? _modRoot;

  /// The sender's [PlayerMods.shipped].
  final bool _shippedMods;
  final bool _viewed;

  /// The address of the native copy of the slice's held paths, 0 when the
  /// slice reads its dependencies whole.
  final int _block;
  final int _files, _folders;

  /// [slice]'s seed, made once per read of its overlays. The seed of a
  /// slice that holds only a part of its dependencies copies the paths that
  /// it holds into native memory, which stays for the life of the process.
  static SliceSeed of(String slice) {
    final o = SliceOverlays.of(slice);
    return o._seed ??= _made(o);
  }

  // alloc-cold: once per read of a slice's overlays.
  static SliceSeed _made(SliceOverlays o) {
    final set = o._view?._held;
    if (set != null && set._block == 0) {
      final n = set.files.length + set.folders.length;
      final p = malloc<Int64>(n == 0 ? 1 : n);
      p.asTypedList(n)
        ..setAll(0, set.files)
        ..setAll(set.files.length, set.folders);
      set._block = p.address;
    }
    return SliceSeed._(
      o.own,
      [for (final l in o._layers) l.dir],
      [for (final l in o._layers) l.place.index],
      [for (final l in o._layers) l.hidden?.toList()],
      [for (final l in o._layers) l.only?.toList()],
      PlayerMods.root,
      PlayerMods.shipped,
      set?._block ?? 0,
      set?.files.length ?? 0,
      set?.folders.length ?? 0,
      viewed: o._viewed,
    );
  }

  // alloc-cold: once per job.
  /// Makes this isolate read [slice] through the sent overlays, unless it
  /// read the same ones already, and returns [slice].
  String adopt() {
    PlayerMods.shipped = _shippedMods;
    PlayerMods.root = _modRoot;
    if (SliceOverlays._cache[slice] case final had? when !_same(had._layers)) {
      SliceOverlays._cache.remove(slice);
    }
    SliceOverlays._cache.putIfAbsent(slice, () {
      final p = Pointer<Int64>.fromAddress(_block);
      return SliceOverlays._(
        slice,
        [
          for (var i = 0; i < _dirs.length; i++)
            _Layer(
              _dirs[i],
              _Place.values[_places[i]],
              hidden: _hidden[i]?.toSet(),
              only: _only[i]?.toSet(),
            ),
        ],
        viewed: _viewed,
        view: _block == 0
            ? null
            : _EpisodeView(
                _PathSet._(
                  p.asTypedList(_files),
                  (p + _files).asTypedList(_folders),
                ),
              ),
      );
    });
    return slice;
  }

  bool _same(List<_Layer> layers) {
    if (layers.length != _dirs.length) return false;
    for (var i = 0; i < layers.length; i++) {
      if (layers[i].dir != _dirs[i]) return false;
    }
    return true;
  }
}
