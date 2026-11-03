// Data files whose layouts the generated registries don't carry: the dialog
// system settings' group maps (both seasons' `.dss`) and S2's blend graphs
// (see formats/s2/data-files.md).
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
  // A BlendGraph's tail after its members: a bool, then, when true, a
  // KeyframedValue<int> (formats/s2/data-files.md "`.bgh`").
  postCodecs['BlendGraph'] = PostCodec(
    (r, o) {
      final has = r.boolean();
      o.extra['keys'] = has ? r.readClass('KeyframedValue<int>') : null;
    },
    (w, o) {
      final keys = o.extra['keys'] as MetaObject?;
      w.boolean(keys != null);
      if (keys != null) w.writeClass(keys);
    },
  );
}
