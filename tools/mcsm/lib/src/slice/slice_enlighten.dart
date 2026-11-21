part of 'slice_job.dart';

extension _SliceEnlighten on SliceRun {
  /// Each 3D scene's Enlighten data into `enlighten/<scene>/`
  /// (formats/port/slice.md "Enlighten"): the exe loads `<scene stem>.enl`
  /// when it opens a scene (the scene handle's name with its extension
  /// replaced; formats/s2/enlighten.md "Where the data comes from"), so a
  /// scene the boot has no such file for has no Enlighten. No scene names
  /// its file, so the walk never reaches it; S1 has none. Blobs equal byte
  /// for byte to one already written (the recap copies' visibility) point
  /// to that file.
  void _enlighten() {
    final scenes = [if (ep == null) main else ...ep!.scenes];
    final written = <({String path, Uint8List bytes})>[];
    var any = false;
    for (final sc in scenes) {
      final enl = syms.nameOf(crc64OfName('${_stem(sc)}.enl'));
      if (enl == null) continue;
      any = true;
      final stem = safeFileName(_stem(sc));
      asset(enl, 'enlighten', () {
        final s = enlightenSlice(need(enl).root as MetaObject);
        final outputs = <String>[
          'enlighten/$stem/manifest.json',
          'enlighten/$stem/materials.json',
        ];
        final where = <String, String>{};
        for (final b in s.blobs) {
          final same = written
              .where((w) => _sameBytes(w.bytes, b.bytes))
              .firstOrNull;
          if (same != null) {
            where[b.name] = '../${same.path.substring('enlighten/'.length)}';
            continue;
          }
          final path = 'enlighten/$stem/${b.name}';
          write(path, b.bytes);
          written.add((path: path, bytes: b.bytes));
          outputs.add(path);
          where[b.name] = b.name;
        }
        final m = s.manifest;
        final probe = _probeMesh(sc);
        if (probe case (final name, final mesh)?) {
          write('enlighten/$stem/probe_mesh.bin', mesh.bytes);
          outputs.add('enlighten/$stem/probe_mesh.bin');
          // The file's own SH sets, per light quality level (null: none),
          // which probe-lit meshes add to their ambient as well.
          final sh = <String?>[];
          for (final (k, set) in mesh.sh.indexed) {
            if (set == null) {
              sh.add(null);
              continue;
            }
            write('enlighten/$stem/probe_sh$k.bin', set);
            outputs.add('enlighten/$stem/probe_sh$k.bin');
            sh.add('probe_sh$k.bin');
          }
          m['probeMesh'] = {
            'source': name,
            'file': 'probe_mesh.bin',
            'tetrahedra': mesh.tetrahedra,
            'vertices': mesh.vertices,
            'sh': sh,
          };
        }
        for (final sys in (m['systems'] as List).cast<Map<String, Object?>>()) {
          final files = (sys['files'] as Map).cast<String, String>();
          sys['files'] = {
            for (final MapEntry(:key, :value) in files.entries)
              key: where[value],
          };
        }
        for (final p in (m['probeSets'] as List).cast<Map<String, Object?>>()) {
          p['file'] = where[p['file']];
        }
        write(
          'enlighten/$stem/manifest.json',
          utf8.encode(
            jsonText({
              'source': enl,
              'scene': sc,
              'basis': const {
                'solve': '../basis_solve.bin',
                'probe': '../basis_probe.bin',
              },
              ...m,
            }),
          ),
        );
        write(
          'enlighten/$stem/materials.json',
          utf8.encode(jsonText(_enlightenMaterials(s, sc))),
        );
        return outputs;
      });
    }
    if (!any) return;
    asset(inst.profile.exeName, 'enlighten basis', () {
      final exe =
          exeBytes ??
          (throw TelltaleFormatError('no exe', source: inst.profile.exeName));
      final b = findEnlightenBasis(exe);
      write('enlighten/basis_solve.bin', b.solve);
      write('enlighten/basis_probe.bin', b.probe);
      return ['enlighten/basis_solve.bin', 'enlighten/basis_probe.bin'];
    });
  }
}

extension _SliceEnlightenMaterials on SliceRun {
  /// [sc]'s Enlighten material table: the materials of the meshes of every
  /// agent its systems name, read from the meshes and their prop chains.
  Map<String, Object?> _enlightenMaterials(EnlightenSlice s, String sc) {
    MetaPropertySet? load(int crc) {
      final n = syms.nameOf(crc);
      final r = n == null ? null : input.root(n);
      return r is MetaPropertySet ? r : null;
    }

    return enlightenMaterials(
      instances: enlightenInstances(s),
      agents: [
        for (final a in g.agents)
          if ((a.scene ?? main).toLowerCase() == sc.toLowerCase())
            (a.name, [for (final m in a.meshes) m.$1]),
      ],
      meshRoot: (m) {
        try {
          return need(m).root;
        } on TelltaleFormatError {
          return null;
        }
      },
      load: load,
    );
  }
}

extension _SliceEnlightenProbes on SliceRun {
  /// [sc]'s probe mesh: the `.probe` its scene agent's `LightEnv Probe
  /// Data` names, when the boot holds it.
  (
    String,
    ({Uint8List bytes, int tetrahedra, int vertices, List<Uint8List?> sh}),
  )?
  _probeMesh(String sc) {
    final agent = g.agents
        .where(
          (a) =>
              a.kind == AgentKind.scene &&
              a.name.toLowerCase() == sc.toLowerCase(),
        )
        .firstOrNull;
    if (agent == null) return null;
    final v = PropChain((crc) {
      final n = syms.nameOf(crc);
      final r = n == null ? null : input.root(n);
      return r is MetaPropertySet ? r : null;
    }).lookup(agent.localProps, 'LightEnv Probe Data')?.value;
    final name = v is MetaHandle ? syms.nameOf(v.crc) : null;
    final bytes = name == null ? null : input.bytesOf(name);
    if (name == null || bytes == null) return null;
    return (name, probeT3Mesh(bytes));
  }
}

bool _sameBytes(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
