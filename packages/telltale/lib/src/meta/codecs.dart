import 'meta_reader.dart';
import 'meta_writer.dart';
import 'value.dart';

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
