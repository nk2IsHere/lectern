part of 'realtime_mode.dart';

// The F1 panel's dock: the handle its left edge drags.
extension _PanelDock on _PlayerAppState {
  Widget _panelHandle(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (d) => _dragPanel(context, d),
        child: Container(width: 6, color: const Color(0xFF2A2D33)),
      ),
    );
  }
}
