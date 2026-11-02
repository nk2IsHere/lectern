/// Malformed or unsupported Telltale data. Carries where it happened.
class TelltaleFormatError implements Exception {
  TelltaleFormatError(this.message, {this.source, this.offset});
  final String message;
  final String? source;
  final int? offset;

  @override
  String toString() {
    final where = [
      if (source != null) source,
      if (offset != null) '@0x${offset!.toRadixString(16)}',
    ].join(' ');
    return 'TelltaleFormatError: $message${where.isEmpty ? '' : ' [$where]'}';
  }
}

/// A file our reader parses but GameApp.exe can't load: it holds a class the
/// exe has no description for (unnamed_types.dart), so the exe's load fails
/// and the game treats the resource as missing. A [TelltaleFormatError]
/// subtype so tolerant runs that don't care record it like any other.
class ExeCannotLoadError extends TelltaleFormatError {
  ExeCannotLoadError(super.message, {super.source, super.offset});

  @override
  String toString() => super.toString().replaceFirst(
    'TelltaleFormatError',
    'ExeCannotLoadError',
  );
}

/// A class version the reader has no layout for (S2's T3Texture v9 and
/// D3DMesh v45 until S2a reads them). A [TelltaleFormatError] subtype so
/// tolerant runs record the file as failed and go on.
class UnsupportedVersionError extends TelltaleFormatError {
  UnsupportedVersionError(
    this.type,
    this.version,
    this.supported, {
    super.source,
    super.offset,
  }) : super('$type version $version unsupported (reader: $supported only)');

  /// The class, its version in the file, and what the reader handles.
  final String type;
  final Object? version;
  final String supported;

  @override
  String toString() => super.toString().replaceFirst(
    'TelltaleFormatError',
    'UnsupportedVersionError',
  );
}

/// The data could not be read at all (missing file, permission denied, I/O
/// failure). A [TelltaleFormatError] subtype so tolerant runs record it like
/// any other unreadable file.
class TelltaleIoError extends TelltaleFormatError {
  TelltaleIoError(super.message, {super.source, super.offset});

  @override
  String toString() =>
      super.toString().replaceFirst('TelltaleFormatError', 'TelltaleIoError');
}
