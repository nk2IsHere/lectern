import 'dart:typed_data';

import '../errors.dart';
import '../io/byte_source.dart';
import '../io/inflate.dart';

typedef ChunkDecryptor = Uint8List Function(Uint8List chunk);
typedef Inflater = Uint8List Function(Uint8List compressed);

/// ttarch2 container kinds. Layouts: docs/formats/ttarch2.md.
enum ContainerKind { nctt, zctt, ectt }

ContainerKind containerKindOf(ByteSource file) {
  final magic = file.length >= 4 ? String.fromCharCodes(file.read(0, 4)) : '';
  return switch (magic) {
    'NCTT' => ContainerKind.nctt,
    'ZCTT' => ContainerKind.zctt,
    'ECTT' => ContainerKind.ectt,
    _ => throw TelltaleFormatError(
      'unknown ttarch2 container magic "$magic"',
      source: file.name,
      offset: 0,
    ),
  };
}

/// Opens the logical (decoded) stream of a ttarch2 file. The stream owns [file].
ContainerStream openContainer(
  ByteSource file, {
  ChunkDecryptor? decrypt,
  Inflater inflate = rawInflate,
  int cacheChunks = 64,
}) {
  final kind = containerKindOf(file);
  if (kind == ContainerKind.nctt) {
    if (file.length < 12) {
      throw TelltaleFormatError(
        'NCTT header truncated',
        source: file.name,
        offset: 4,
      );
    }
    final len = ByteReader(
      file.read(4, 8),
      source: file.name,
      baseOffset: 4,
    ).u64();
    if (len + 12 != file.length) {
      throw TelltaleFormatError(
        'NCTT length $len does not match file size ${file.length}',
        source: file.name,
        offset: 4,
      );
    }
    return ContainerStream._nctt(file, len);
  }
  if (kind == ContainerKind.ectt && decrypt == null) {
    throw TelltaleFormatError(
      'ECTT archive needs a decryptor (game key)',
      source: file.name,
    );
  }
  if (file.length < 12) {
    throw TelltaleFormatError(
      'chunk header truncated',
      source: file.name,
      offset: 4,
    );
  }
  final h = ByteReader(file.read(4, 8), source: file.name, baseOffset: 4);
  final chunkSize = h.u32();
  final n = h.u32();
  final tableLen = 8 * (n + 1);
  if (chunkSize == 0 || n == 0 || 12 + tableLen > file.length) {
    throw TelltaleFormatError(
      'bad chunk header (size $chunkSize, count $n)',
      source: file.name,
      offset: 4,
    );
  }
  final t = ByteReader(
    file.read(12, tableLen),
    source: file.name,
    baseOffset: 12,
  );
  final offsets = List<int>.generate(n + 1, (_) => t.u64(), growable: false);
  if (offsets.first != 12 + tableLen || offsets.last != file.length) {
    throw TelltaleFormatError(
      'chunk table does not span the file',
      source: file.name,
      offset: 12,
    );
  }
  for (var i = 0; i < n; i++) {
    if (offsets[i + 1] <= offsets[i]) {
      throw TelltaleFormatError(
        'chunk offsets not increasing at $i',
        source: file.name,
        offset: 12 + 8 * i,
      );
    }
  }
  final s = ContainerStream._chunked(
    file,
    kind,
    chunkSize,
    offsets,
    kind == ContainerKind.ectt ? decrypt : null, // only ECTT is encrypted
    inflate,
    cacheChunks,
  );
  s._length = (n - 1) * chunkSize + s._chunk(n - 1).length;
  return s;
}

class ContainerStream implements ByteSource {
  ContainerStream._nctt(this._file, int length)
    : kind = ContainerKind.nctt,
      _chunkSize = 0,
      _offsets = const [],
      _decrypt = null,
      _inflate = rawInflate,
      _cacheSize = 0,
      _length = length;

  ContainerStream._chunked(
    this._file,
    this.kind,
    this._chunkSize,
    this._offsets,
    this._decrypt,
    this._inflate,
    this._cacheSize,
  );

  final ByteSource _file;
  final ContainerKind kind;
  final int _chunkSize;
  final List<int> _offsets;
  final ChunkDecryptor? _decrypt;
  final Inflater _inflate;
  final int _cacheSize;
  final _cache = <int, Uint8List>{}; // insertion-ordered: LRU
  int _length = 0;

  @override
  String get name => _file.name;
  @override
  int get length => _length;
  int get chunkCount => kind == ContainerKind.nctt ? 0 : _offsets.length - 1;

  Uint8List _chunk(int i) {
    final hit = _cache.remove(i);
    if (hit != null) return _cache[i] = hit;
    var raw = _file.read(_offsets[i], _offsets[i + 1] - _offsets[i]);
    if (_decrypt != null) raw = _decrypt(raw);
    final Uint8List out;
    if (raw.length == _chunkSize) {
      out = raw; // stored uncompressed (ttarchext behaviour; unseen in MCSM)
    } else {
      try {
        out = _inflate(raw);
      } on FormatException catch (e) {
        throw TelltaleFormatError(
          'chunk $i failed to inflate (${e.message}); wrong key or corrupt data',
          source: name,
          offset: _offsets[i],
        );
      }
    }
    final isLast = i == _offsets.length - 2;
    if (isLast
        ? (out.isEmpty || out.length > _chunkSize)
        : out.length != _chunkSize) {
      throw TelltaleFormatError(
        'chunk $i inflated to ${out.length} bytes (chunk size $_chunkSize)',
        source: name,
        offset: _offsets[i],
      );
    }
    _cache[i] = out;
    if (_cache.length > _cacheSize) _cache.remove(_cache.keys.first);
    return out;
  }

  @override
  Uint8List read(int offset, int length) {
    checkReadRange(this, offset, length);
    if (kind == ContainerKind.nctt) return _file.read(12 + offset, length);
    final out = Uint8List(length);
    var done = 0;
    while (done < length) {
      final pos = offset + done;
      final chunk = _chunk(pos ~/ _chunkSize);
      final within = pos % _chunkSize;
      final avail = chunk.length - within;
      final take = avail < length - done ? avail : length - done;
      out.setRange(done, done + take, chunk, within);
      done += take;
    }
    return out;
  }

  /// Decodes every chunk once; throws [TelltaleFormatError] on the first bad one.
  void verifyAllChunks() {
    for (var i = 0; i < chunkCount; i++) {
      _cache.remove(i);
      _chunk(i);
    }
  }

  @override
  void close() {
    _cache.clear();
    _file.close();
  }
}
