// S2's loading screen, its overlay's black background and the turning
// blocks of its icon sprite at the view's bottom right
// [SRC ui_loadingScreen.overlay, ui_loadingScreenIcon.sprite].
import 'dart:async';

import 'package:flutter/widgets.dart';

import '../theme/ui_skin.dart';
import '../theme/ui_theme.dart';

/// The loading screen's textures.
const loadingTextures = ['ui_loadingScreenIcon'];

/// S2's loading screen. The icon is the overlay's sprite at 0.9, 0.833 of
/// the view, 0.05 of its width wide and 0.09 of its height high, its 8
/// frames of a 3 by 3 texture shown at 8 a second.
class UiLoadingScreen extends StatefulWidget {
  const UiLoadingScreen({super.key});

  @override
  State<UiLoadingScreen> createState() => _UiLoadingScreenState();
}

class _UiLoadingScreenState extends State<UiLoadingScreen> {
  static const _frames = 8, _grid = 3;
  int _frame = 0;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
      const Duration(milliseconds: 125),
      (_) => setState(() => _frame = (_frame + 1) % _frames),
    );
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final col = _frame % _grid, row = _frame ~/ _grid;
    const k = 1 / _grid;
    return UiView(
      background: const ColoredBox(color: Color(0xFF000000)),
      child: Stack(
        children: [
          UiAt(
            left: 0.9 * uiReferenceWidth,
            top: 0.833 * uiReferenceHeight,
            child: Builder(
              builder: (context) {
                final px = UiScale.of(context);
                return SizedBox(
                  width: 0.05 * uiReferenceWidth * px,
                  height: 0.09 * uiReferenceHeight * px,
                  child: UiImage(
                    'ui_loadingScreenIcon',
                    region: Rect.fromLTWH(col * k, row * k, k, k),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
