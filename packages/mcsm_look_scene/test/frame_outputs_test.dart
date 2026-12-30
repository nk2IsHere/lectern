import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:prismarine_render/prismarine_render.dart' show PresentProgram;

/// Two mods with a last pass. The one registered last draws while it is active.
void main() {
  tearDown(FrameOutputs.clear);

  test('the last active output draws, and one that goes gives way', () {
    expect(FrameOutputs.output, isNull);
    // A renderer that opens before the first mod hears of it.
    var heard = 0;
    void hear() => heard++;
    FrameOutputs.changes.addListener(hear);
    addTearDown(() => FrameOutputs.changes.removeListener(hear));
    final low = _Output('low'), high = _Output('high');
    FrameOutputs.register(low);
    expect(heard, 1);
    final joined = FrameOutputs.output!;
    var changes = 0;
    joined.addListener(() => changes++);
    final r = joined.open(displayValues: false);
    expect(r.next(1)!.pixel, 'low');
    FrameOutputs.register(high);
    expect(FrameOutputs.output, same(joined));
    expect(r.next(1)!.pixel, 'high');
    expect(FrameOutputs.renderPrefs(const {}), {'by': 'high'});
    high.active = false;
    expect(r.next(1)!.pixel, 'low');
    low.active = false;
    expect(r.next(1), isNull);
    expect(FrameOutputs.active, isFalse);
    high.active = true;
    FrameOutputs.unregister(high);
    expect(r.next(1), isNull);
    expect(changes, 5);
    r.close();
    expect((low.closed, high.closed), (1, 1));
  });
}

final class _Output extends ChangeNotifier implements FrameOutput {
  _Output(this.name);

  final String name;
  int closed = 0;
  bool _active = true;

  @override
  bool get active => _active;
  set active(bool on) {
    _active = on;
    notifyListeners();
  }

  @override
  double get peak => 1;
  @override
  Map<String, String> renderPrefs(Map<String, String> prefs) => {'by': name};
  @override
  FrameOutputRenderer open({required bool displayValues}) => _Renderer(this);
}

final class _Renderer extends FrameOutputRenderer {
  _Renderer(this.output);

  final _Output output;

  @override
  PresentProgram? next(double brightness) => PresentProgram(
    vertex: 'v',
    pixel: output.name,
    block: '',
    values: Uint8List(0),
  );
  @override
  void close() => output.closed++;
}
