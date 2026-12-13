import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

Map<String, Object?> _imap(String name, List<(int, int, String)> m) => {
  'root': {
    r'$type': 'InputMapper',
    'mName': name,
    'mMappedEvents': [
      for (final (code, type, fn) in m)
        {
          r'$type': 'InputMapper::EventMapping',
          'mInputCode': code,
          'mEvent': type,
          'mScriptFunction': fn,
          'mControllerIndexOverride': -1,
        },
    ],
  },
};

/// The exe's pad poll and the pad bindings (see formats/telltale/engine-api/
/// input.md, "Game pads").
void main() {
  late SessionFixture f;
  setUp(() {
    f = SessionFixture(
      prepare: (fx) => fx.json(
        'json/imap/Pad.imap.json',
        _imap('Pad.imap', [
          for (final c in [
            0x200,
            0x201,
            0x206,
            0x207,
            0x20c,
            0x20d,
            0x20e,
            0x20f,
            0x300,
            0x301,
            0x304,
          ]) ...[(c, 0, 'On'), (c, 1, 'On')],
          (0x400, 0, 'OnStick'),
          (0x401, 0, 'OnStick'),
          (0x402, 0, 'OnStick'),
          (0x310, 0, 'OnStick'),
        ]),
      ),
    );
    f.session.controls.focused = true;
    f.run('''
      function On(e) rec(string.format("%x", e.code), e.type, e.controller) end
      function OnStick(e)
        rec(string.format("%x", e.code), e.type, string.format("%.6f %.6f", e.x, e.y))
      end
      InputMapperActivate("Pad")
    ''');
    f.tick();
    f.out.clear();
  });
  tearDown(() => f.close());

  /// The first poll of a pad: the hat's "up" (0 in the BSS) is let go and
  /// the trigger axis' rest value posted.
  void connect([PadState pad = PadState.idle]) {
    f.session.controls.pad = pad;
    f.tick();
    expect(f.out, ['402 0 0.003922 0.000000', '20c 1 -1']);
    f.out.clear();
  }

  test('without a pad the poll posts nothing and the pad codes are '
      'unsupported', () {
    f.tick(3);
    expect(f.out, isEmpty);
    f.run('''
      rec(InputHasJoystick(), IsJoystickXbox(), InputSupportsJoystick(),
          InputIsJoystickEnabled())
      for _, c in ipairs({0x200, 0x20f, 0x300, 0x301, 0x330, 0x310, 0x400,
                          0x402, 0x41, 0x510}) do
        rec(string.format("%x", c), InputPlatformSupportsEvent(c))
      end
    ''');
    expect(f.out, [
      'false false true true',
      '200 false',
      '20f false',
      '300 true',
      '301 true',
      '330 true',
      '310 true',
      '400 false',
      '402 false',
      '41 false',
      '510 false',
    ]);
  });

  test('a pad makes the pad codes supported and IsJoystickXbox true', () {
    connect();
    f.run('''
      rec(InputHasJoystick(), IsJoystickXbox(),
          InputPlatformSupportsEvent(1024), InputPlatformSupportsEvent(0x20d))
    ''');
    expect(f.out, ['true true true true']);
  });

  test('the trigger codes as buttons follow the exe of the season', () {
    connect();
    f.run(
      'rec(InputPlatformSupportsEvent(0x208), InputPlatformSupportsEvent(0x209))',
    );
    expect(f.out, ['true true']);
    expect(GameExe.gameApp.triggerCodesNeedButtons, isFalse);
    expect(GameExe.minecraft2.triggerCodesNeedButtons, isTrue);
    for (final c in [0x208, 0x209]) {
      expect(
        platformSupportsEvent(c, hasJoystick: true, triggerButtons: false),
        isFalse,
      );
    }
    expect(
      platformSupportsEvent(0x20d, hasJoystick: true, triggerButtons: false),
      isTrue,
    );
  });

  test('A posts button 0 then Confirm; B button 1 then Cancel; Back and '
      'Start swap codes', () {
    connect();
    PadState press(List<int> n) =>
        PadState(buttons: n.fold(0, (b, i) => b | 1 << i));
    f.session.controls.pad = press([PadState.buttonA]);
    f.tick();
    f.session.controls.pad = PadState.idle;
    f.tick();
    f.session.controls.pad = press([PadState.buttonB]);
    f.tick();
    f.session.controls.pad = press([PadState.buttonBack, PadState.buttonStart]);
    f.tick();
    expect(f.out, [
      '200 0 -1',
      '300 0 -1',
      '200 1 -1',
      '300 1 -1',
      '201 0 -1',
      '301 0 -1',
      '201 1 -1',
      '301 1 -1',
      '206 0 -1',
      '207 0 -1',
    ]);
  });

  test('a second A press within 0.35 s posts mouse double left instead', () {
    connect();
    final a = PadState(buttons: 1 << PadState.buttonA);
    for (final p in [a, PadState.idle, a, PadState.idle, a]) {
      f.session.controls.pad = p;
      f.tick(); // 1/30 s apart
    }
    expect(f.out, [
      '200 0 -1',
      '300 0 -1',
      '200 1 -1',
      '300 1 -1',
      '304 1 -1', // the second press
      '200 1 -1',
      '300 1 -1',
      '200 0 -1', // the third counts again
      '300 0 -1',
    ]);
  });

  test('the hat: each direction its own code, diagonals both', () {
    connect();
    f.session.controls.pad = PadState(
      pov: PadState.povOf(up: true, right: true),
    );
    f.tick();
    f.session.controls.pad = PadState(pov: PadState.povOf(right: true));
    f.tick();
    f.session.controls.pad = PadState.idle;
    f.tick();
    expect(f.out, ['20c 0 -1', '20e 0 -1', '20c 1 -1', '20e 1 -1']);
  });

  test('sticks: per-axis dead zone, rescaled, y up; posted on change', () {
    connect();
    f.session.controls.pad = PadState.of(leftStick: (0.2, -0.2));
    f.tick(); // inside the dead zone: 0, unchanged
    f.session.controls.pad = PadState.of(leftStick: (1, 1));
    f.tick();
    f.tick(); // unchanged
    f.session.controls.pad = PadState.of(
      leftStick: (1, 0),
      rightStick: (-1, 0.5),
    );
    f.tick();
    expect(f.out, [
      '400 0 1.000000 1.000000',
      // y is the negated 0: −0, as the exe's sign flip (xorps −0.0) gives.
      '400 0 1.000000 -0.000000',
      // ry 0.5 up: DirectInput 16383 → byte 63 → −0.505882, past the dead
      // zone → −0.318772 rescaled; y negated.
      '401 0 -1.000000 0.318772',
    ]);
  });

  test('triggers share one axis: the left negative, the right positive', () {
    connect();
    f.session.controls.pad = PadState.of(lt: 1);
    f.tick();
    f.session.controls.pad = PadState.of(rt: 1);
    f.tick();
    f.session.controls.pad = PadState.of(lt: 1, rt: 1);
    f.tick();
    expect(f.out, [
      '402 0 -1.000000 0.000000',
      '402 0 1.000000 0.000000',
      '402 0 0.003922 0.000000',
    ]);
  });

  test('a disabled joystick moves its own cursor and posts mouse moves', () {
    connect();
    f.run('InputEnableJoystick(false) rec(InputIsJoystickEnabled())');
    f.session.controls.pad = PadState.of(leftStick: (1, 1));
    f.tick();
    f.tick();
    expect(f.out, [
      'false',
      '310 0 648.000000 472.000000',
      '310 0 656.000000 464.000000',
    ]);
  });

  test('the deadzone and vibration setters do nothing', () {
    connect();
    f.run('InputSetJoystickDeadzone(0, 0) InputSetVibration(1, true, 0.5)');
    f.session.controls.pad = PadState.of(leftStick: (0.2, 0));
    f.tick();
    expect(f.out, isEmpty);
  });

  test('a closed gate drops the poll\'s events; its last values move on', () {
    connect();
    f.session.controls.focused = false;
    f.session.controls.pad = PadState(buttons: 1 << PadState.buttonB);
    f.tick();
    f.session.controls.focused = true;
    f.tick();
    expect(f.out, isEmpty);
    f.session.controls.pad = PadState.idle;
    f.tick();
    expect(f.out, ['201 1 -1', '301 1 -1']);
  });

  test('the route form round-trips', () {
    for (final p in [
      PadState.idle,
      PadState.of(
        buttons: 5,
        up: true,
        leftStick: (0.5, -1),
        rightStick: (-0.25, 0.75),
        lt: 0.3,
        xbox: false,
      ),
    ]) {
      expect(PadState.fromJson(p.toJson()), p);
    }
  });
}
