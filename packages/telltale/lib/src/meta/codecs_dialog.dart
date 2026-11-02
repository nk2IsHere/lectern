// Dialogs: polymorphic child and condition sets, object props, visibility
// conditions, exchanges and the Dlg tail.
part of 'codecs.dart';

void _registerDialogCodecs() {
  List<MetaObject> readPoly(MetaReader r) {
    final n = r.u32();
    return [
      for (var i = 0; i < n; i++)
        () {
          final crc = r.u64();
          return r.readClass(
            r.reg.typeNameOf(crc) ??
                r.fail('polymorphic object of unknown class ${_hex(crc)}'),
          );
        }(),
    ];
  }

  void writePoly(MetaWriter w, List<MetaObject> items) {
    w.u32(items.length);
    for (final o in items) {
      w
        ..u64(w.reg.crcOfType(o.type))
        ..writeClass(o);
    }
  }

  for (final t in ['DlgChildSet', 'DlgConditionSet']) {
    customCodecs[t] = CustomCodec(
      (r, _) => readPoly(r),
      (w, _, v) => writePoly(w, (v as List).cast<MetaObject>()),
    );
  }
  postCodecs['DlgObjectProps'] = PostCodec(
    (r, o) {
      final f = o['mFlags'] as int;
      for (final (bit, name) in const [
        (1, 'user'),
        (2, 'production'),
        (4, 'tool'),
      ]) {
        if (f & bit != 0) o.extra[name] = r.read('PropertySet');
      }
    },
    (w, o) {
      final f = o['mFlags'] as int;
      for (final (bit, name) in const [
        (1, 'user'),
        (2, 'production'),
        (4, 'tool'),
      ]) {
        if (f & bit != 0) w.write('PropertySet', o.extra[name]);
      }
    },
  );
  postCodecs['DlgVisibilityConditions'] = PostCodec(
    (r, o) {
      if ((o['mFlags'] as int) & 1 != 0) o.extra['rule'] = r.readClass('Rule');
    },
    (w, o) {
      if ((o['mFlags'] as int) & 1 != 0) {
        w.writeClass(o.extra['rule'] as MetaObject);
      }
    },
  );
  postCodecs['DlgNodeExchange'] = PostCodec(
    (r, o) {
      final f = ((o['Baseclass_DlgNode'] as MetaObject)['mFlags'] as int);
      if (f & 1 != 0) r.fail('DlgNodeExchange NoteCollection not supported');
      if (f & 2 != 0) o.extra['lines'] = r.readClass('DlgLineCollection');
    },
    (w, o) {
      final f = ((o['Baseclass_DlgNode'] as MetaObject)['mFlags'] as int);
      if (f & 2 != 0) w.writeClass(o.extra['lines'] as MetaObject);
    },
  );
  postCodecs['Dlg'] = PostCodec(
    (r, o) {
      final nf = r.u32();
      o.extra['folders'] = [
        for (var i = 0; i < nf; i++) r.readClass('DlgFolder'),
      ];
      o.extra['nodes'] = readPoly(r);
      if (r.pos < r.end) o.extra['toolFlag'] = r.boolean();
    },
    (w, o) {
      final folders = (o.extra['folders'] as List).cast<MetaObject>();
      w.u32(folders.length);
      folders.forEach(w.writeClass);
      writePoly(w, (o.extra['nodes'] as List).cast<MetaObject>());
      if (o.extra.containsKey('toolFlag')) {
        w.boolean(o.extra['toolFlag'] as bool);
      }
    },
  );
}
