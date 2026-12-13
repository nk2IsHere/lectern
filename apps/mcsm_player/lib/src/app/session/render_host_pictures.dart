// The plans on their way to a picture: a plan waiting for its record and
// the window the next plans are drawn for.
part of 'render_host.dart';

/// A plan arrived from the build isolate with its request's clock, the
/// arrival on it, the completer that ends its frame's flight and its place
/// among the plans asked for ([RenderHost.asked]).
final class _Waiting {
  _Waiting(this.built, this.asked, this.done, this.seq);
  final BuiltPlan built;
  final Stopwatch asked;
  final Completer<void> done;
  final int seq;
  int arrivedUs = 0;
}

/// The agents that the screens of play draw in the renderer's place.
extension RenderHostHidden on RenderHost {
  /// Draws none of [agents] from the next plan on (PlanMaker.hostHidden).
  // alloc-cold: a change of the screens' agents
  void setHostHidden(Set<String> agents) {
    _remote?.setHostHidden(agents);
    _maker?.hostHidden = agents;
  }
}

extension _Window on RenderHost {
  /// Keeps [_window] while its size holds (a new record only on a change).
  void _setWindow(int width, int height) {
    final w = _window;
    if (w != null && w.$1 == width && w.$2 == height) return;
    // alloc: once per render-size change
    _window = (width, height);
  }
}
