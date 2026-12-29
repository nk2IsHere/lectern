import 'package:flutter/gestures.dart'
    show kBackMouseButton, kPrimaryButton, kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart' show PadState;
import 'package:mcsm_player/src/app/platform/bindings.dart';
import 'package:mcsm_player/src/app/platform/fight_bindings.dart';
import 'package:mcsm_player/src/app/platform/input_map.dart';
import 'package:mcsm_player/src/app/platform/mod_actions.dart';
import 'package:mcsm_ui/mcsm_ui.dart' show UiBoundInputs, UiInput;
import 'package:prismarine_pad/prismarine_pad.dart' hide PadState;

UiInput _k(LogicalKeyboardKey k) => UiInput.key(k.keyId);

void main() {
  test('the defaults post what the game expects for every input', () {
    final b = InputBindings.defaults();
    for (final k in [
      LogicalKeyboardKey.keyW,
      LogicalKeyboardKey.shiftRight,
      LogicalKeyboardKey.tab,
      LogicalKeyboardKey.f2,
      LogicalKeyboardKey.period,
      LogicalKeyboardKey.escape,
    ]) {
      expect(postedOf(b.gameInput(_k(k))!)?.vk, vkOf(k), reason: '$k');
    }
    expect(postedOf(b.gameInput(const UiInput.mouse(kPrimaryButton))!), (
      vk: 1,
      code: 0x1080,
      mouse: true,
    ));
    expect(b.gameInput(const UiInput.mouse(kBackMouseButton)), isNotNull);
    expect(postedOf(const UiInput.mouse(kBackMouseButton)), isNull);
    expect(b.padIdentity, isTrue);
  });

  test('a free fight has keys of its own while it runs', () {
    final b = InputBindings.defaults();
    final space = _k(LogicalKeyboardKey.space), j = _k(LogicalKeyboardKey.keyJ);
    const right = UiInput.mouse(kSecondaryButton);
    b.fight.running = true;
    // The first keys give the game what it gets without a fight.
    for (final a in fightActions) {
      expect(b.gameInput(b.fight.keys[a.id]!.first!), a.game, reason: a.id);
    }
    // The dodge alone has a code that no key of the game gives in a fight.
    final alt = _k(LogicalKeyboardKey.altLeft), c = _k(LogicalKeyboardKey.keyC);
    expect((b.gameInput(alt), b.gameInput(c)), (c, null));
    expect(b.toJson().containsKey('fight'), isFalse);
    // J jumps, and Space does nothing in a fight.
    expect(b.bindFight('jump', 0, j).note, contains('Jump'));
    expect((b.gameInput(j), b.gameInput(space)), (space, null));
    // Another action that has the key takes the old one.
    final r = b.bindFight('guard', 0, j);
    expect(r.moved, 'jump');
    expect((b.gameInput(j), b.gameInput(right)), (right, space));
    // The steps keep their keys.
    expect(b.bindFight('bow', 0, _k(LogicalKeyboardKey.keyW)).refused, isTrue);
    final kept = InputBindings.fromJson(b.toJson());
    expect(kept.fight.running, isFalse);
    expect((kept.gameInput(j), kept.gameInput(space)), (j, space));
    kept.fight.running = true;
    expect((kept.gameInput(j), kept.gameInput(right)), (right, space));
  });

  test('a new key swaps with the action that had it', () {
    final b = InputBindings.defaults();
    // Q for Move Forward: Q Action takes W, the forward key's old place.
    final r = b.bindKey('forward', 0, _k(LogicalKeyboardKey.keyQ));
    expect(r.moved, 'actionQ');
    expect(r.note, contains('Q Action'));
    expect(
      b.gameInput(_k(LogicalKeyboardKey.keyQ)),
      _k(LogicalKeyboardKey.keyW),
    );
    expect(
      b.gameInput(_k(LogicalKeyboardKey.keyW)),
      _k(LogicalKeyboardKey.keyQ),
    );
    // A key of no action, bound to Run.
    b.bindKey('run', 1, _k(LogicalKeyboardKey.controlLeft));
    expect(
      postedOf(b.gameInput(_k(LogicalKeyboardKey.controlLeft))!)?.vk,
      0x10,
    );
    // The right Shift, moved out of Run, no longer runs.
    expect(b.gameInput(_k(LogicalKeyboardKey.shiftRight)), isNull);
    // The side button of the mouse clicks.
    b.bindKey('select', 1, const UiInput.mouse(kBackMouseButton));
    expect(
      b.gameInput(const UiInput.mouse(kBackMouseButton)),
      const UiInput.mouse(kPrimaryButton),
    );
    // A cleared slot: the key does nothing.
    b.bindKey('pause', 0, null);
    expect(b.gameInput(_k(LogicalKeyboardKey.space)), isNull);
    // A pad's buttons are refused.
    expect(b.bindKey('menu', 1, const UiInput.pad(0)).refused, isTrue);
    // Kept and read back.
    final again = InputBindings.fromJson(b.toJson());
    expect(again.keys, b.keys);
  });

  test('a developer key swaps with a game action as the game\'s keys do, '
      'and gives itself up while the developer group is hidden', () {
    final b = InputBindings.defaults();
    // F1 for the Pause Menu's second slot leaves the panel without a key.
    final r = b.bindKey('menu', 1, _k(LogicalKeyboardKey.f1));
    expect(r.moved, 'panel');
    expect(b.developer['panel'], [null, null]);
    expect(b.developerAction(LogicalKeyboardKey.f1.keyId), isNull);
    expect(
      b.gameInput(_k(LogicalKeyboardKey.f1)),
      _k(LogicalKeyboardKey.escape),
    );
    // T for the review gives Show Selectables the review's F7.
    b.bindKey('review', 0, _k(LogicalKeyboardKey.keyT));
    expect(b.developerAction(LogicalKeyboardKey.keyT.keyId), 'review');
    expect(b.keys['selectables']!.first, _k(LogicalKeyboardKey.f7));
    // The developer tools take no mouse button.
    expect(
      b.bindKey('dump', 1, const UiInput.mouse(kPrimaryButton)).refused,
      isTrue,
    );
    // Hidden, the dump's F12 goes to the Pause Menu and the dump keeps none.
    final hidden = b.bindKey(
      'menu',
      0,
      _k(LogicalKeyboardKey.f12),
      developerShown: false,
    );
    expect(hidden.moved, isNull);
    expect(b.developer['dump'], [null, null]);
    // Its default again.
    b.resetDeveloper('panel');
    expect(b.developerAction(LogicalKeyboardKey.f1.keyId), 'panel');
    final again = InputBindings.fromJson(b.toJson());
    expect(again.developer, b.developer);
  });

  test('a pad binding swaps two buttons and drives the game\'s pad', () {
    final b = InputBindings.defaults();
    // The physical Y is the game's A; the physical A becomes its Y.
    final r = b.bindPad('a', const UiInput.pad(3));
    expect(r.moved, 'y');
    expect(b.padIdentity, isFalse);
    final y = padStateOf(const PadReading(connected: true, buttons: 1 << 3), b);
    expect(y.pressed(PadState.buttonA), isTrue);
    // The right trigger as the game's B: pressed past half way.
    b.bindPad('b', const UiInput.pad(UiInput.padRightTrigger));
    final rt = padStateOf(
      const PadReading(connected: true, rightTrigger: 0.8),
      b,
    );
    expect(rt.pressed(PadState.buttonB), isTrue);
    expect(rt.z, padStateOf(const PadReading(connected: true)).z);
    expect(InputBindings.fromJson(b.toJson()).pad, b.pad);
    // A broken pad entry gives the default pad.
    expect(
      InputBindings.fromJson({
        'pad': {'a': 'pad:1'},
      }).padIdentity,
      isTrue,
    );
  });

  test('the prompts show the first bound slot and the bound pad button', () {
    final b = InputBindings.defaults();
    expect(b.shown, same(UiBoundInputs.none));
    b.bindKey('actionQ', 0, _k(LogicalKeyboardKey.keyF));
    b.bindKey('actionE', 0, null);
    b.bindKey('actionE', 1, _k(LogicalKeyboardKey.keyG));
    b.bindPad('a', const UiInput.pad(2));
    final s = b.shown;
    expect(s.shown(_k(LogicalKeyboardKey.keyQ)), _k(LogicalKeyboardKey.keyF));
    expect(s.shown(_k(LogicalKeyboardKey.keyE)), _k(LogicalKeyboardKey.keyG));
    // Run keeps Shift in its first slot.
    expect(
      s.shown(_k(LogicalKeyboardKey.shiftLeft)),
      _k(LogicalKeyboardKey.shiftLeft),
    );
    expect(s.shown(const UiInput.pad(0)), const UiInput.pad(2));
    expect(s.shown(const UiInput.pad(2)), const UiInput.pad(0));
  });

  group("a mod's action", () {
    final h = _k(LogicalKeyboardKey.keyH), w = _k(LogicalKeyboardKey.keyW);
    ModAction action(String id, {UiInput? key, UiInput? button}) => ModAction(
      mod: 'm',
      modLabel: 'M',
      id: id,
      label: id,
      key: key,
      button: button,
    );
    tearDown(ModActions.drop);

    test('has the key that it asks for when no other action has it', () {
      final b = InputBindings.defaults();
      final one = action('one', key: h, button: const UiInput.pad(6));
      final two = action('two', key: h);
      final three = action('three', key: w);
      [one, two, three].forEach(ModActions.add);
      expect(b.modAction(h), same(one));
      expect(b.modAction(const UiInput.pad(6)), same(one));
      expect(b.modInputs(two), [null, null, null]);
      expect(b.modAction(w), isNull);
      // The player gives the key to a game's action and takes it back.
      expect(b.bindKey('run', 0, h).note, contains('no longer does one'));
      expect(b.modInputs(one), [null, null, const UiInput.pad(6)]);
      expect(b.bindMod(two, 1, h).note, contains('no longer does Run'));
      expect(b.modAction(h), same(two));
      expect(b.keys['run']!.first, isNull);
      expect(b.bindMod(three, 0, w).moved, 'forward');
      expect(b.modAction(w), same(three));
      final again = InputBindings.fromJson(b.toJson());
      expect(again.mods, b.mods);
      expect(again.modAction(w), same(three));
      // Without a key of its own it still gets W, which no action has now.
      b.resetMod(three);
      expect(b.mods, isNot(contains('m/three')));
      expect(b.modAction(w), same(three));
      ModActions.drop('m');
      expect(b.modAction(h), isNull);
    });

    test('takes no key of the pause menu and no input of another kind', () {
      final b = InputBindings.defaults();
      final a = action('one');
      ModActions.add(a);
      final escape = _k(LogicalKeyboardKey.escape);
      expect(b.bindMod(a, 0, escape).refused, isTrue);
      expect(b.bindMod(a, 2, const UiInput.pad(padStart)).refused, isTrue);
      expect(b.bindMod(a, 0, const UiInput.pad(1)).refused, isTrue);
      expect(b.bindMod(a, 0, const UiInput.mouse(1)).refused, isTrue);
      expect(b.bindMod(a, 2, h).refused, isTrue);
      expect(b.bindMod(a, 2, const UiInput.pad(1)).refused, isFalse);
      expect(b.modInputs(a), [null, null, const UiInput.pad(1)]);
      b.bindKey('menu', 0, h);
      expect(b.opensMenu(h), isTrue);
      expect(b.opensMenu(escape), isFalse);
    });
  });
}
