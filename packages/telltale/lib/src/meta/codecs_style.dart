// Style guides: overridable prop owners and the counted palette lists.
part of 'codecs.dart';

void _registerStyleCodecs() {
  // ActingOverridablePropOwner (StyleGuide, ActingPaletteClass): the
  // serialization flags 0xBEEFF00D are followed by a u32: 0 → an inline
  // PropertySet of the overridable values follows.
  postCodecs['ActingOverridablePropOwner'] = PostCodec(
    (r, o) {
      if (_flagsOf(o['mSerializationFlags']) == 0xbeeff00d) {
        final empty = r.u32();
        o.extra['empty'] = empty;
        if (empty == 0) o.extra['overrides'] = r.read('PropertySet');
      }
    },
    (w, o) {
      if (_flagsOf(o['mSerializationFlags']) == 0xbeeff00d) {
        final empty = o.extra['empty'] as int;
        w.u32(empty);
        if (empty == 0) w.write('PropertySet', o.extra['overrides']);
      }
    },
  );
  // StyleGuide's palette classes and each class's palettes and groups are
  // written after the members: a count, then each object's members.
  PostCodec counted(List<(String, String)> lists) => PostCodec(
    (r, o) {
      for (final (key, type) in lists) {
        final n = r.u32();
        o.extra[key] = [for (var i = 0; i < n; i++) r.readClass(type)];
      }
    },
    (w, o) {
      for (final (key, _) in lists) {
        final items = (o.extra[key] as List).cast<MetaObject>();
        w.u32(items.length);
        for (final i in items) {
          w.writeClass(i);
        }
      }
    },
  );
  postCodecs['StyleGuide'] = counted([('classes', 'ActingPaletteClass')]);
  postCodecs['ActingPaletteClass'] = counted([
    ('palettes', 'ActingPalette'),
    ('groups', 'ActingPaletteGroup'),
  ]);
}
