import 'dart:convert';
import 'dart:typed_data';

import '../strings.dart';
import 'chunks.dart';
import 'schema.dart';

/// A node of a bank's RIFF tree (docs/formats/fmod-bank.md "Chunk tree").
sealed class BankNode {
  const BankNode();

  /// `LIST(type)` for lists, the chunk id otherwise.
  String get key;
}

final class BankList extends BankNode {
  BankList(this.type, this.children);
  final String type;
  final List<BankNode> children;
  @override
  String get key => 'LIST($type)';
}

/// A chunk decoded by its layout (`chunkLayout`).
final class BankRecord extends BankNode {
  BankRecord(this.id, this.record);
  final String id;
  final Map<String, Object?> record;
  @override
  String get key => id;
}

/// A chunk kept as bytes: `SND ` sample data, the strings bank `STDT` (read by
/// [StringTable]), and empty chunks.
final class BankRaw extends BankNode {
  BankRaw(this.id, this.body);
  final String id;
  final Uint8List body;
  @override
  String get key => id;
}

/// Children of each item LIST, exactly and in file order.
const _itemChildren = <String, List<String>>{
  'IBUS': ['IBSB', 'BUS ', 'LIST(PRPS)'],
  'GBUS': ['GBSB', 'BUS ', 'LIST(PRPS)'],
  'RBUS': ['RBSB', 'BUS ', 'LIST(PRPS)'],
  'MBUS': ['MBSB', 'BUS ', 'LIST(PRPS)'],
  'BEFF': ['BEFB', 'PMEF', 'LIST(PRPS)'],
  'PEFF': ['PEFB', 'PMEF', 'LIST(PRPS)'],
  'SEFF': ['SEFB', 'LIST(PRPS)'],
  'EVNT': ['EVTB', 'LIST(PRPS)'],
  'TMLN': ['TLNB', 'LIST(TRNS)', 'CTRO'],
  'TRAN': ['TRNB', 'TRTL'],
  'PMLO': ['PMLB', 'CTRO'],
  'PARM': ['PRMB', 'LIST(PRPS)'],
  'MUIT': ['MUIB', 'PLST', 'INST', 'LIST(PRPS)'],
  'SPIT': ['SPIB', 'PLST', 'INST', 'LIST(PRPS)'],
  'PRIT': ['PRIB', 'INST', 'LIST(PRPS)'],
  'EVIT': ['EVIB', 'INST', 'LIST(PRPS)'],
  'WAIT': ['WAIB', 'INST', 'LIST(PRPS)'],
  'VCA ': ['VCAB', 'LIST(PRPS)'],
  'MODU': ['MODB', 'LIST(PRPS)'],
  'SNAP': ['SNAB', 'LIST(PRPS)'],
};

/// Collection LIST type → the item keys it may hold. Empty: must be empty.
const _collectionItems = <String, List<String>>{
  'IBSS': ['LIST(IBUS)'],
  'GBSS': ['LIST(GBUS)'],
  'RBSS': ['LIST(RBUS)'],
  'MBSS': ['LIST(MBUS)'],
  'BEFX': ['LIST(BEFF)'],
  'PEFX': ['LIST(PEFF)'],
  'SEFX': ['LIST(SEFF)'],
  'SCFX': ['SCEF'],
  'VCAS': ['VCA ', 'LIST(VCA )'],
  'EVTS': ['LIST(EVNT)'],
  'TLNS': ['LIST(TMLN)'],
  'PMLS': ['LIST(PMLO)'],
  'PRMS': ['LIST(PARM)'],
  'CTRS': ['CTRL'],
  'CRVS': ['CURV'],
  'MPGS': ['MAP '],
  'MUIS': ['LIST(MUIT)'],
  'SPIS': ['LIST(SPIT)'],
  'PRIS': ['LIST(PRIT)'],
  'EVIS': ['LIST(EVIT)'],
  'WAIS': ['LIST(WAIT)'],
  'SNAS': ['LIST(SNAP)'],
  'WAVS': ['WAV '],
  'MODS': ['MODU', 'LIST(MODU)'],
  'TRNS': ['LIST(TRAN)'],
  'PRPS': ['PROP'],
  // Effect instruments and loose waveforms: never non-empty in S1/S2, not decoded.
  'EFIS': [],
  'LWVS': [],
};

/// An FMOD Studio 1.x bank with every metadata chunk decoded
/// (docs/formats/fmod-bank.md). [toBytes] rebuilds the original file exactly.
class BankModel {
  BankModel._(this.version, this.compatVersion, this.children);

  /// Parses [bytes] strictly; anything unexpected is a [FormatException].
  static BankModel parse(Uint8List bytes) => _Parser(bytes).parse();

  final int version, compatVersion;

  /// `FMT `, `LIST(PROJ)`, then the `SND ` chunks.
  final List<BankNode> children;

  BankList get project => children[1] as BankList;

  /// The items of the collection `LIST(type)` in the project, without its LCNT.
  List<BankNode> collection(String type) {
    for (final c in project.children) {
      if (c is BankList && c.type == type) {
        return [
          for (final i in c.children)
            if (i.key != 'LCNT') i,
        ];
      }
    }
    return const [];
  }

  /// Chunk id → number of decoded records.
  Map<String, int> recordCounts() {
    final out = <String, int>{};
    void walk(BankNode n) {
      switch (n) {
        case BankList():
          n.children.forEach(walk);
        case BankRecord():
          out[n.id] = (out[n.id] ?? 0) + 1;
        case BankRaw():
      }
    }

    children.forEach(walk);
    return out;
  }

  Uint8List toBytes() {
    final body = BytesBuilder(copy: false)..add(latin1.encode('FEV '));
    for (final c in children) {
      _emit(c, body);
    }
    final b = body.takeBytes();
    return (BytesBuilder(copy: false)
          ..add(latin1.encode('RIFF'))
          ..add(_u32(b.length))
          ..add(b))
        .takeBytes();
  }

  void _emit(BankNode n, BytesBuilder out) {
    switch (n) {
      case BankList():
        final body = BytesBuilder(copy: false)..add(latin1.encode(n.type));
        for (final c in n.children) {
          _emit(c, body);
        }
        _chunk('LIST', body.takeBytes(), out);
      case BankRecord():
        final layout = chunkLayout(n.id, version)!;
        _chunk(n.id, RecordWriter(version, n.id).write(layout, n.record), out);
      case BankRaw():
        _chunk(n.id, n.body, out);
    }
  }

  static void _chunk(String id, Uint8List body, BytesBuilder out) {
    out
      ..add(latin1.encode(id))
      ..add(_u32(body.length))
      ..add(body);
    if (body.length.isOdd) out.addByte(0);
  }

  static Uint8List _u32(int v) =>
      Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little);

  /// The tree as JSON: records with their fields, raw chunks by size.
  Map<String, Object?> toJson() => {
    'formatVersion': version,
    'compatVersion': compatVersion,
    'tree': [for (final c in children) _json(c)],
  };

  static Object _json(BankNode n) => switch (n) {
    BankList() => {
      'list': n.type,
      'children': [for (final c in n.children) _json(c)],
    },
    BankRecord() => {'chunk': n.id, 'record': n.record},
    BankRaw() => {'chunk': n.id, 'size': n.body.length},
  };
}

/// A walked chunk: [offset] is its header's file offset.
class _Raw {
  _Raw(this.id, this.type, this.offset, this.body, this.children);
  final String id;
  final String? type;
  final int offset;
  final Uint8List body;
  final List<_Raw> children;
  String get key => type == null ? id : 'LIST($type)';
}

class _Parser {
  _Parser(this.bytes) : d = ByteData.sublistView(bytes);
  final Uint8List bytes;
  final ByteData d;
  late final int version;

  Never bad(int at, String m) => throw FormatException('FEV @$at: $m');

  BankModel parse() {
    if (bytes.length < 12 ||
        latin1.decode(bytes.sublist(0, 4)) != 'RIFF' ||
        latin1.decode(bytes.sublist(8, 12)) != 'FEV ') {
      bad(0, 'not a RIFF FEV bank');
    }
    final size = d.getUint32(4, Endian.little);
    if (8 + size != bytes.length) {
      bad(4, 'RIFF size ${8 + size} != file size ${bytes.length}');
    }
    final top = walk(12, bytes.length);
    if (top.length < 2 || top[0].key != 'FMT ' || top[1].key != 'LIST(PROJ)') {
      bad(
        12,
        'expected FMT then LIST(PROJ), found ${top.take(2).map((c) => c.key).join(', ')}',
      );
    }
    final fmt = RecordReader(
      top[0].body,
      0x3F,
      'FMT @${top[0].offset}',
    ).read(chunkLayout('FMT ', 0x3F)!);
    version = fmt['fileVersion'] as int;
    if (!supportedBankVersions.contains(version)) {
      bad(
        top[0].offset,
        'bank version 0x${version.toRadixString(16)} is not supported '
        '(${supportedBankVersions.map((v) => '0x${v.toRadixString(16)}').join(', ')})',
      );
    }
    final proj = project(top[1]);
    final snd = top.sublist(2);
    for (final c in snd) {
      if (c.key != 'SND ') bad(c.offset, 'unexpected top-level ${c.key}');
    }
    checkSounds(proj, snd);
    return BankModel._(version, fmt['compatVersion'] as int, [
      BankRecord('FMT ', fmt),
      proj,
      for (final c in snd) BankRaw(c.id, c.body),
    ]);
  }

  /// Chunks in [start, end); odd sizes are followed by a zero pad byte inside the parent.
  List<_Raw> walk(int start, int end) {
    final out = <_Raw>[];
    var p = start;
    while (p < end) {
      if (p + 8 > end) {
        bad(p, 'chunk header overruns its parent (ends at $end)');
      }
      final id = latin1.decode(bytes.sublist(p, p + 4));
      final size = d.getUint32(p + 4, Endian.little);
      final body = p + 8;
      if (size > end - body) {
        bad(p, '$id of $size bytes overruns its parent (ends at $end)');
      }
      if (id == 'LIST') {
        if (size < 4) bad(p, 'LIST is shorter than its type tag');
        out.add(
          _Raw(
            id,
            latin1.decode(bytes.sublist(body, body + 4)),
            p,
            Uint8List.sublistView(bytes, body + 4, body + size),
            walk(body + 4, body + size),
          ),
        );
      } else {
        out.add(
          _Raw(
            id,
            null,
            p,
            Uint8List.sublistView(bytes, body, body + size),
            const [],
          ),
        );
      }
      p = body + size;
      if (size.isOdd) {
        if (p >= end) bad(p, 'missing pad byte after $id');
        if (bytes[p] != 0) bad(p, 'non-zero pad byte after $id');
        p++;
      }
    }
    return out;
  }

  BankList project(_Raw c) {
    final seen = <String>{};
    for (final k in c.children) {
      // collection() and SNDH lookups take the first copy; a second would be ignored.
      if (!seen.add(k.key)) bad(k.offset, 'repeated PROJ child ${k.key}');
    }
    return BankList('PROJ', [
      for (final k in c.children)
        if (k.type != null)
          collection(k)
        else
          switch (k.id) {
            'BNKI' => record(k),
            'SNDH' => k.body.isEmpty ? BankRaw(k.id, k.body) : record(k),
            'STDT' => strings(k),
            'STBL' =>
              k.body.isEmpty
                  ? BankRaw(k.id, k.body)
                  : bad(k.offset, 'STBL is not empty (not decoded)'),
            _ => bad(k.offset, 'unknown PROJ chunk ${k.key}'),
          },
    ]);
  }

  BankRaw strings(_Raw k) {
    if (k.body.isNotEmpty) {
      try {
        StringTable.parse(k.body);
      } on FormatException catch (e) {
        bad(k.offset, e.message);
      }
    }
    return BankRaw(k.id, k.body);
  }

  BankList collection(_Raw c) {
    final allowed =
        _collectionItems[c.type] ??
        bad(c.offset, 'unknown collection ${c.key}');
    if (c.children.isEmpty) return BankList(c.type!, []);
    if (allowed.isEmpty) {
      bad(c.offset, '${c.key} is not empty (its items are not decoded)');
    }
    final first = c.children.first;
    if (first.key != 'LCNT') {
      bad(first.offset, '${c.key} starts with ${first.key}, not LCNT');
    }
    final lcnt = record(first);
    final n = lcnt.record['count'] as int;
    final items = c.children.sublist(1);
    if (items.length != n) {
      bad(first.offset, '${c.key}: LCNT $n but ${items.length} items');
    }
    return BankList(c.type!, [
      lcnt,
      for (final it in items) item(it, allowed, c),
    ]);
  }

  BankNode item(_Raw it, List<String> allowed, _Raw parent) {
    if (!allowed.contains(it.key)) {
      bad(
        it.offset,
        '${parent.key} holds ${it.key}, expected ${allowed.join(' or ')}',
      );
    }
    if (it.type == null) return record(it);
    final want =
        _itemChildren[it.type] ?? bad(it.offset, 'unknown item ${it.key}');
    final keys = [for (final k in it.children) k.key];
    if (keys.length != want.length ||
        [
          for (var i = 0; i < keys.length; i++) keys[i] == want[i],
        ].contains(false)) {
      bad(
        it.offset,
        '${it.key} children ${keys.join(', ')}, expected ${want.join(', ')}',
      );
    }
    return BankList(it.type!, [
      for (final k in it.children)
        if (k.type != null)
          collection(k)
        else if (k.id == 'TRTL' && k.body.isEmpty && version >= 0x44)
          BankRaw(
            k.id,
            k.body,
          ) // 0x44+: an unused transition timeline is left empty
        else
          record(k),
    ]);
  }

  BankRecord record(_Raw k) {
    final layout =
        chunkLayout(k.id, version) ??
        bad(
          k.offset,
          'no layout for ${k.id} at version 0x${version.toRadixString(16)}',
        );
    final what = '${k.id}@${k.offset}';
    final rec = RecordReader(k.body, version, what).read(layout);
    // Backstop for the byte-exact rebuild: a value read from a non-canonical encoding
    // (a long-form X16 below 0x8000, a string with a BOM) would be written back
    // differently.
    final again = RecordWriter(version, what).write(layout, rec);
    var same = again.length == k.body.length;
    for (var i = 0; same && i < again.length; i++) {
      same = again[i] == k.body[i];
    }
    if (!same) {
      bad(k.offset, '$what is not canonical: it would not rebuild byte-exact');
    }
    return BankRecord(k.id, rec);
  }

  /// SNDH lists one sound per SND chunk; each lies at the end of its SND body,
  /// after zero padding.
  void checkSounds(BankList proj, List<_Raw> snd) {
    final sndh = proj.children
        .whereType<BankRecord>()
        .where((r) => r.id == 'SNDH')
        .firstOrNull;
    final sounds = (sndh?.record['sounds'] as List?) ?? const [];
    if (sounds.length != snd.length) {
      bad(
        12,
        'SNDH lists ${sounds.length} sounds, the bank has ${snd.length} SND chunks',
      );
    }
    for (var i = 0; i < snd.length; i++) {
      final s = sounds[i] as Map<String, Object?>;
      final off = s['offset'] as int, size = s['size'] as int;
      final start = snd[i].offset + 8, end = start + snd[i].body.length;
      if (off < start || off + size != end) {
        bad(
          snd[i].offset,
          'SNDH sound $i ($off + $size) does not end the SND body ($start..$end)',
        );
      }
      for (var p = start; p < off; p++) {
        if (bytes[p] != 0) bad(p, 'non-zero SND padding');
      }
    }
  }
}
