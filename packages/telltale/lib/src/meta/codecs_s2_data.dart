// Data files whose layouts the generated registries don't carry: the dialog
// system settings' group maps (both seasons' `.dss`; see
// formats/s2/data-files.md "`.dss`").
part of 'codecs.dart';

void _registerS2DataCodecs() {
  // DlgObjectPropsMap has no members of its own: u32 n, then n ×
  // GroupDefinition (formats/s2/data-files.md "`.dss`").
  postCodecs['DlgObjectPropsMap'] = PostCodec(
    (r, o) {
      final n = r.u32();
      if (n > r.end - r.pos) r.fail('DlgObjectPropsMap: count $n past end');
      o.extra['groups'] = [
        for (var i = 0; i < n; i++)
          r.readClass('DlgObjectPropsMap::GroupDefinition'),
      ];
    },
    (w, o) {
      final groups = (o.extra['groups'] as List).cast<MetaObject>();
      w.u32(groups.length);
      groups.forEach(w.writeClass);
    },
  );
}
