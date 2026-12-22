// A picture of a mod's screen, from the mod's own pictures or the season's
// kit.
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../theme/ui_theme.dart';
import 'mod_scope.dart';

/// The mod's picture `pictures/<name>.png`, or the kit's texture of that
/// name where the mod has none. Its size is the picture's own in reference
/// pixels unless [width] or [height] is given. It draws nothing until it is
/// read.
class ModPicture extends StatefulWidget {
  const ModPicture({
    super.key,
    required this.name,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.color,
    this.opacity = 1,
    this.nearest = false,
  });

  final String name;
  final double? width, height;
  final BoxFit fit;

  /// A colour that the picture is multiplied with.
  final Color? color;
  final double opacity;

  /// Draws each pixel as a sharp block at any size.
  final bool nearest;

  @override
  State<ModPicture> createState() => _ModPictureState();
}

class _ModPictureState extends State<ModPicture> {
  /// The name whose read is under way or ended.
  String? _asked;

  Future<void> _read(ModScope scope, UiKit kit) async {
    final name = _asked = widget.name;
    if (name.isEmpty) return;
    final own = await scope.screens.loadPicture(scope.screen.files, name);
    if (own == null) await kit.assets.loadImage(name);
    if (mounted && widget.name == name) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final scope = ModScope.of(context);
    final kit = UiTheme.of(context);
    final ui.Image? image =
        scope.screens.picture(scope.screen.files, widget.name) ??
        (scope.screens.pictureRead(scope.screen.files, widget.name)
            ? kit.assets.image(widget.name)
            : null);
    if (image == null && _asked != widget.name) unawaited(_read(scope, kit));
    if (image == null) {
      return SizedBox(width: widget.width, height: widget.height);
    }
    return RawImage(
      image: image,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      color: widget.color,
      colorBlendMode: BlendMode.modulate,
      opacity: widget.opacity == 1
          ? null
          : AlwaysStoppedAnimation(widget.opacity),
      filterQuality: widget.nearest ? FilterQuality.none : FilterQuality.medium,
    );
  }
}
