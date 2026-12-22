// The plans on their way to a picture: a plan waiting for its record, the
// window the next plans are drawn for and the plan of each finished picture.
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

  /// Moves the drawn camera from the next plan on (PlanMaker.cameraShift).
  // alloc-cold: a change that a mod asks for
  void setCameraShift(CameraShift? shift) {
    _remote?.setCameraShift(shift);
    _maker?.cameraShift = shift;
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

/// The plan number of each presentation copy of the runner, which keeps eight
/// copies at most. It is the plan whose frame last made the copy the newest
/// picture.
final class _CopySeqs {
  final _copies = List<Object?>.filled(8, null);
  final _seqs = Int64List(8);
  int _next = 0;

  /// Notes that the frame of plan [seq] finished with [copy] as the newest
  /// picture. A copy that another frame made the newest keeps its plan.
  void note(Object? copy, int seq) {
    if (copy == null) return;
    for (var i = 0; i < _copies.length; i++) {
      if (identical(_copies[i], copy)) {
        if (seq > _seqs[i]) _seqs[i] = seq;
        return;
      }
    }
    _copies[_next] = copy;
    _seqs[_next] = seq;
    _next = (_next + 1) % _copies.length;
  }

  /// Returns the plan whose picture is in [copy], or [otherwise] for a copy
  /// not noted.
  int seqOf(Object copy, int otherwise) {
    for (var i = 0; i < _copies.length; i++) {
      if (identical(_copies[i], copy)) return _seqs[i];
    }
    return otherwise;
  }
}
