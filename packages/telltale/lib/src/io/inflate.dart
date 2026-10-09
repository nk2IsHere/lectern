import 'dart:io';
import 'dart:typed_data';

/// Raw (headerless) deflate, as used by ttarch2 chunks.
Uint8List rawInflate(Uint8List compressed) =>
    Uint8List.fromList(ZLibDecoder(raw: true).convert(compressed));
