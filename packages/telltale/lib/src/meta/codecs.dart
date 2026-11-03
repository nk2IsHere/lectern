import 'dart:typed_data';

import '../hash/crc64.dart';
import 'meta_reader.dart';
import 'meta_writer.dart';
import 'value.dart';

part 'codecs_assets.dart';
part 'codecs_assets_s2.dart';
part 'codecs_dialog.dart';
part 'codecs_events.dart';
part 'codecs_material_s2.dart';
part 'codecs_props.dart';
part 'codecs_s2_data.dart';
part 'codecs_scene.dart';
part 'codecs_style.dart';

/// Reads/writes a whole value of a type whose wire format is not member-driven.
class CustomCodec {
  const CustomCodec(this.read, this.write);
  final Object? Function(MetaReader r, String type) read;
  final void Function(MetaWriter w, String type, Object? value) write;
}

/// Reads/writes a tail after a class's members (stored in [MetaObject.extra]).
class PostCodec {
  const PostCodec(this.read, this.write);
  final void Function(MetaReader r, MetaObject o) read;
  final void Function(MetaWriter w, MetaObject o) write;
}

final Map<String, CustomCodec> customCodecs = {};
final Map<String, PostCodec> postCodecs = {};

String _hex(int v) => hex64(v);

bool _registered = false;

/// Registers every codec (idempotent). Called by MetaReader/MetaWriter constructors.
void registerCoreCodecs() {
  if (_registered) return;
  _registered = true;
  _registerPropsCodecs();
  _registerSceneCodecs();
  _registerEventsCodecs();
  _registerDialogCodecs();
  _registerStyleCodecs();
  _registerAssetsCodecs();
  _registerAssetsS2Codecs();
  _registerMaterialS2Codecs();
  _registerS2DataCodecs();
}

/// A `Flags` member's value (an int, or its object's `mFlags`).
int _flagsOf(Object? v) => switch (v) {
  final int i => i & 0xffffffff,
  MetaObject(:final fields) when fields['mFlags'] is int =>
    (fields['mFlags'] as int) & 0xffffffff,
  _ => 0,
};
