import 'dart:convert';
import 'dart:typed_data';

import 'fsb5.dart';
import 'strings.dart';

/// A RIFF chunk: [offset] is where its body starts, [size] the body length.
class RiffChunk {
  RiffChunk(this.id, this.listType, this.offset, this.size, this.children);
  final String id;
  final String? listType;
  final int offset, size;
  final List<RiffChunk> children;

  /// `LIST(PROJ)` for lists, the id otherwise.
  String get key => listType == null ? id : '$id($listType)';
}

/// An FMOD Studio 1.x bank: RIFF `FEV ` (docs/formats/audio.md).
class FevBank {
  FevBank._(this.bytes, this.root);

  factory FevBank.parse(Uint8List bytes) {
    if (bytes.length < 12 ||
        ascii.decode(bytes.sublist(0, 4), allowInvalid: true) != 'RIFF' ||
        ascii.decode(bytes.sublist(8, 12), allowInvalid: true) != 'FEV ') {
      throw const FormatException('FEV: not a RIFF FEV bank');
    }
    final d = ByteData.sublistView(bytes);
    final end = (8 + d.getUint32(4, Endian.little)).clamp(0, bytes.length);

    List<RiffChunk> walk(int start, int stop) {
      final out = <RiffChunk>[];
      var p = start;
      while (p + 8 <= stop) {
        final id = latin1.decode(bytes.sublist(p, p + 4));
        final size = d.getUint32(p + 4, Endian.little);
        final body = p + 8;
        if (body + size > stop) {
          throw FormatException('FEV: chunk $id at $p overruns its parent');
        }
        if (id == 'LIST' || id == 'RIFF') {
          if (size < 4) {
            throw FormatException(
              'FEV: $id at $p is shorter than its type tag',
            );
          }
          final type = latin1.decode(bytes.sublist(body, body + 4));
          out.add(
            RiffChunk(
              id,
              type,
              body + 4,
              size - 4,
              walk(body + 4, body + size),
            ),
          );
        } else {
          out.add(RiffChunk(id, null, body, size, const []));
        }
        p = body + size + (size & 1); // RIFF pads odd chunks to even
      }
      return out;
    }

    return FevBank._(
      bytes,
      RiffChunk('RIFF', 'FEV ', 12, end - 12, walk(12, end)),
    );
  }

  final Uint8List bytes;
  final RiffChunk root;

  /// The first chunk at [path] (e.g. `LIST(PROJ)/STDT`), searching the whole tree
  /// for the first path component.
  RiffChunk? find(String path) {
    final parts = path.split('/');
    RiffChunk? search(List<RiffChunk> chunks, int i) {
      for (final c in chunks) {
        if (c.key == parts[i]) {
          if (i == parts.length - 1) return c;
          final hit = search(c.children, i + 1);
          if (hit != null) return hit;
        }
        final deep = i == 0 ? search(c.children, 0) : null;
        if (deep != null) return deep;
      }
      return null;
    }

    return search(root.children, 0);
  }

  /// Body bytes of the chunk at [path], or null.
  Uint8List? chunk(String path) {
    final c = find(path);
    return c == null
        ? null
        : Uint8List.sublistView(bytes, c.offset, c.offset + c.size);
  }

  (int, int) get formatVersion {
    final f = chunk('FMT ');
    if (f == null || f.length < 8) return (0, 0);
    final d = ByteData.sublistView(f);
    return (d.getUint32(0, Endian.little), d.getUint32(4, Endian.little));
  }

  /// `BNKI`'s first 16 bytes as GUID text.
  String? get bankGuid {
    final b = chunk('BNKI');
    return b == null || b.length < 16 ? null : guidText(b);
  }

  /// The GUID of every `EVTB` in a `LIST(EVNT)` (events and snapshots).
  List<String> get eventGuids {
    final out = <String>[];
    void walk(List<RiffChunk> chunks, bool inEvent) {
      for (final c in chunks) {
        if (c.id == 'EVTB' && inEvent && c.size >= 16) {
          out.add(guidText(bytes.sublist(c.offset, c.offset + 16)));
        }
        walk(c.children, c.key == 'LIST(EVNT)');
      }
    }

    walk(root.children, false);
    return out;
  }

  /// The FSB5 the `SNDH` header points at ({u32, u32 fsbOffset, u32 fsbSize}), or
  /// null when the bank holds no sounds.
  Fsb5? get fsb {
    final h = chunk('SNDH');
    if (h == null || h.length < 12) return null;
    final d = ByteData.sublistView(h);
    final offset = d.getUint32(4, Endian.little),
        size = d.getUint32(8, Endian.little);
    if (size == 0) return null;
    return Fsb5.parse(bytes, offset: offset);
  }

  /// The strings bank's table, when this is one.
  StringTable? get strings {
    final s = chunk('LIST(PROJ)/STDT');
    return s == null ? null : StringTable.parse(s);
  }
}
