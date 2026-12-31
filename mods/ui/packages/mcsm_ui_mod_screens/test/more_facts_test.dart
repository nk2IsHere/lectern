// The facts of the prompts, the reticle, the popups, the death screen, the
// inventory and the crafting pages. The values are those that the games gave in
// both seasons, with other texts. [LOCAL ui_trace of Ep101 and Ep201]
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_ui_mod_screens/mcsm_ui_mod_screens.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

typedef _Items = Map<String, Map<String, Object>>;

void main() {
  registerUiModScreens();
  tearDown(() {
    UiActiveInput.bound.value = UiBoundInputs.none;
    UiActiveInput.use(pad: false);
  });

  UiReplica shown(String screen, _Items items) {
    final m = UiModel()..open(screen);
    for (final MapEntry(key: item, value: values) in items.entries) {
      m.set(screen, item, 'shown', true);
      for (final MapEntry(:key, :value) in values.entries) {
        m.set(screen, item, key, value);
      }
    }
    return UiReplica()..apply(m.takeDelta()!);
  }

  _Items? facts(String name, String screen, _Items items) {
    final what = UiReplaceables.all[name]!;
    expect(what.models, contains(screen));
    final out = <String, Map<String, Object>>{};
    final shows = what.facts(
      UiScreenContext(shown(screen, items).screens[screen]!, (_) {}),
      (item, key, value) => (out[item] ??= {})[key] = value,
    );
    return shows ? out : null;
  }

  Offset? press(String name, String screen, _Items items, String item) =>
      UiReplaceables.all[name]!.press!(
        UiScreenContext(shown(screen, items).screens[screen]!, (_) {}),
        item,
        'press',
      );

  group('prompt', () {
    const at = {'x': 0.5, 'y': 0.821, 'sx': 0.443, 'sy': 0.443};

    test('a key of both seasons', () {
      for (final (agent, mesh) in const [
        ('ui_action_promptLeft', 'ui_action_promptKeyboardq'),
        ('ui_quicktimeEvent_promptLeft', 'ui_quicktimeEvent_promptKeyboardq'),
      ]) {
        final got = facts('prompt', 'qte', {
          agent: {...at, 'mesh': '$mesh.d3dmesh'},
        });
        expect(got!.values.single, {
          'kind': 'press',
          'x': 0.5,
          'y': 0.821,
          'fade': 1.0,
          'input': 'q',
          'ready': true,
        }, reason: agent);
      }
    });

    test('an arrow key and a trigger', () {
      final got = facts('prompt', 'qte', {
        'ui_quicktimeEvent_promptUp': {
          ...at,
          'mesh': 'ui_quicktimeEvent_promptKeyboardUp.d3dmesh',
        },
        'ui_quicktimeEvent_promptTriggerLeft': {
          ...at,
          'mesh': 'ui_quicktimeEvent_promptTriggerLeft.d3dmesh',
        },
      });
      expect([for (final p in got!.values) p['input']], ['up', 'pad lt']);
    });

    test('the input that the player set', () {
      const q = UiInput.key(0x71), f = UiInput.key(0x66);
      const items = {
        'ui_action_promptLeft': {
          ...at,
          'mesh': 'ui_action_promptKeyboardq.d3dmesh',
        },
      };
      UiActiveInput.bound.value = UiBoundInputs({
        q: [f],
      }, const []);
      expect(facts('prompt', 'qte', items)!.values.single['input'], 'f');
      // The player gave the action no key at all.
      UiActiveInput.bound.value = UiBoundInputs({
        q: [null],
      }, const []);
      expect(facts('prompt', 'qte', items)!.values.single['input'], isNull);
    });

    test('the wait for the moment to press', () {
      const ring = 'ui_action_PromptKeyboardProgressQ';
      double? left(double u, double v, {String? shown}) {
        final p = facts('prompt', 'qte', {
          'ui_action_promptLeft': {
            ...at,
            'mesh': 'ui_action_promptKeyboardq.d3dmesh',
            'tex.$ring': ?shown,
            'mu.$ring': u,
            'mv.$ring': v,
          },
        })!.values.single;
        expect(p['ready'], p['left'] == null);
        return p['left'] as double?;
      }

      expect(left(0, 0), 1);
      expect(left(0.25, 0), 0.875);
      expect(left(0, 0.25), 0.5);
      expect(left(0.75, 0.25, shown: ring), 0.125);
      expect(left(0, 0, shown: ''), isNull);
    });

    test('the arrows and their ways', () {
      const mesh = {'mesh': 'ui_quicktimeEvent_arrow.d3dmesh'};
      final got = facts('prompt', 'qte', {
        // A scene can turn an arrow. It stays the one for its key.
        'ui_quicktimeEvent_arrowLeft': {
          ...mesh,
          'yx': 0.022,
          'yy': -0.225,
          'tex.ui_quicktimeEvent_arrow': 'ui_quicktimeEvent_arrow',
        },
        'ui_quicktimeEvent_arrowDown': {
          ...mesh,
          'yx': -0.07,
          'yy': 0.234,
          'tex.ui_quicktimeEvent_arrow': 'ui_quicktimeEvent_arrowSuccess',
        },
        // One of several arrows, whose name has no direction.
        'ui_quicktimeEvent_multiArrow1': {...mesh, 'yx': 0.01, 'yy': -0.2},
        'ui_action_arrowRight': const {},
      })!;
      // The arrows that the games put into the 3D scene are there too.
      final scene = facts('prompt', 'qte', {
        'ui_quicktimeEventInWorld_arrowUp': {...mesh, 'yx': 0.0, 'yy': -0.2},
        'ui_actionInWorld_left_arrow': const {'world': true},
      })!;
      expect([for (final p in scene.values) p['direction']], ['up', 'left']);
      expect(
        {for (final p in got.values) p['direction']: p['done'] ?? false},
        {'up': false, 'down': true, 'left': false, 'right': false},
      );
      expect(got.values.map((p) => p['kind']).toSet(), {'direction'});
      expect(got.values.any((p) => p.containsKey('input')), isFalse);
    });

    test('a struggle and how far it is', () {
      final one = facts('prompt', 'struggle', {
        'ui_struggle_buttonMash': {
          ...at,
          'mesh': 'ui_action_promptFacebuttonDown.d3dmesh',
        },
        'ui_struggle_mashProgressFill': {'fill2': 0.4},
      });
      expect(one!.values.single, {
        'kind': 'mash',
        'x': 0.5,
        'y': 0.821,
        'fade': 1.0,
        'input': 'pad a',
        'ready': true,
        'filled': 0.4,
      });
      // Season Two puts the button into the scene. Its picture shows a ring
      // that does not move.
      const ring = 'ui_quicktimeEvent_PromptKeyboardQProgress';
      final two = facts('prompt', 'qte', {
        'ui_quicktimeEventInworld_struggleMash': {
          'world': true,
          'x': 0.453,
          'y': 0.568,
          'mesh': 'ui_quicktimeEvent_promptKeyboardQ.d3dmesh',
          'tex.$ring': ring,
        },
        'ui_quicktimeEvent_struggleMashProgressFill': {'fill1': 1.0},
      });
      expect(two!.values.single, {
        'kind': 'mash',
        'x': 0.453,
        'y': 0.568,
        'fade': 1.0,
        'input': 'q',
        'ready': true,
        'filled': 1.0,
      });
    });

    test('the rings to hold a button', () {
      const ring = 'ui_pressAndHold_defaultRingInner';
      Object? input(_Items more) => facts('prompt', 'pressAndHold', {
        ring: const {'mesh': '$ring.d3dmesh'},
        ...more,
      })!.values.single['input'];
      expect(
        input({
          'ui_pressAndHold_defaultFacebutton': const {
            'texture': 'ui_pressAndHold_actionPromptMouse',
          },
        }),
        'mouse left',
      );
      expect(input(const {}), 'pad a');
      expect(
        facts('prompt', 'qte', {
          'ui_quicktimeEvent_promptDown': {
            ...at,
            'mesh': 'ui_quicktimeEvent_promptFacebuttonDown.d3dmesh',
          },
          'ui_quicktimeEvent_pressReleaseFill': const {},
        })!.values.single['kind'],
        'hold',
      );
    });

    test('the ones that the renderer draws in the scene', () {
      final what = UiReplaceables.all['prompt']!;
      final screen = shown('qte', const {
        'ui_actionInWorld_b_icon': {'world': true},
        'ui_actionInWorld_a_icon': {'world': true, 'shown': false},
        'ui_action_promptLeft': {},
      }).screens['qte']!;
      final hidden = what.inScene!(UiScreenContext(screen, (_) {}));
      expect(hidden, contains('ui_actionInWorld_b_icon'));
      expect(hidden, isNot(contains('ui_actionInWorld_a_icon')));
      expect(hidden, isNot(contains('ui_action_promptLeft')));
      // The meter and the arrow of a struggle go with its button.
      expect(
        hidden,
        contains('ui_quicktimeEventInworld_struggleMashProgressFill'),
      );
      final none = shown('qte', const {
        'ui_action_promptLeft': {},
      }).screens['qte']!;
      expect(what.inScene!(UiScreenContext(none, (_) {})), isEmpty);
    });

    test('nothing without a prompt', () {
      expect(facts('prompt', 'qte', const {'scene': {}}), isNull);
    });
  });

  group('reticle', () {
    const cursor = {
      'ui_reticle_cursorDefault': {'x': 0.5, 'y': 0.4},
    };

    test('over nothing', () {
      expect(facts('reticle', 'reticle', cursor), {
        'cursor': {'x': 0.5, 'y': 0.4, 'over': false, 'fight': false},
      });
    });

    test('over a thing with its verbs', () {
      const items = {
        ...cursor,
        'ui_reticle_textNoun': {'text': 'Lever', 'textAlpha': 0.5},
        'ui_reticle_icon1': {
          'text': 'Pull',
          'x': 0.54,
          'y': 0.45,
          'textColor': 4294967040.0,
        },
        // A verb whose label the game has faded out.
        'ui_reticle_icon2': {'text': 'Push', 'textAlpha': 0.0},
      };
      final verb = {
        'number': 1.0,
        'text': 'Pull',
        'selected': true,
        'x': 0.54,
        'y': 0.45,
        'fade': 1.0,
      };
      expect(facts('reticle', 'reticle', items), {
        'thing': {'text': 'Lever', 'fade': 0.5},
        'verbs#1': verb,
        'cursor': {'x': 0.5, 'y': 0.4, 'over': true, 'fight': false},
      });
      UiActiveInput.use(pad: true);
      expect(facts('reticle', 'reticle', items)!['verbs#1'], {
        ...verb,
        'input': 'pad a',
      });
    });
  });

  group('popup', () {
    // Season Two's box. Its first button is the lower one.
    const box = {
      'ui_dialogBox_window': {'alpha': 0.5},
      'ui_dialogbox_header': {'text': 'Title'},
      'ui_dialogbox_message': {'text': 'A question'},
      'ui_dialogBox_button1': {
        'text': 'No',
        'x': 0.5,
        'y': 0.634,
        'sx': 0.093,
        'sy': 0.093,
        'bx0': -2.5,
        'by0': -0.4,
        'bx1': 2.5,
        'by1': 0.4,
      },
      'ui_dialogBox_button2': {
        'text': 'Yes',
        'texture': 'ui_dialogBox_buttonSelected',
        'x': 0.5,
        'y': 0.542,
        'sx': 0.093,
        'sy': 0.093,
        'bx0': -2.5,
        'by0': -0.4,
        'bx1': 2.5,
        'by1': 0.4,
      },
    };

    test('a dialog box', () {
      expect(facts('popup', 'dialogBox', box), {
        'popup': {'title': 'Title', 'text': 'A question', 'fade': 0.5},
        'buttons#1': {'number': 1.0, 'label': 'Yes', 'selected': true},
        'buttons#2': {'number': 2.0, 'label': 'No', 'selected': false},
      });
      final at = press('popup', 'dialogBox', box, 'buttons#2')!;
      expect(at.dx, closeTo(0.5, 1e-9));
      expect(at.dy, closeTo(0.634, 1e-9));
      expect(press('popup', 'dialogBox', box, 'buttons#3'), isNull);
      expect(press('popup', 'dialogBox', box, 'popup'), isNull);
    });

    test('a popup of a menu', () {
      const menu = {
        'ui_popup_window': <String, Object>{},
        'ui_popup_header': {'text': 'Title'},
        'ui_popup_message': {'text': 'A question'},
        'ui_popup_button1_button': {'rollover': true},
        'ui_popup_button1_label': {'text': 'Fine'},
      };
      expect(facts('popup', 'menu', menu)!['buttons#1'], {
        'number': 1.0,
        'label': 'Fine',
        'selected': true,
      });
      // The menu alone is no popup.
      expect(
        facts('popup', 'menu', const {
          'ui_diagram_touch': {'text': 'Look'},
        }),
        isNull,
      );
    });

    test('keeps the cursor out of the hidden buttons', () {
      final screen = shown('dialogBox', box).screens['dialogBox']!;
      final off = UiReplaceables.all['popup']!.pointer!;
      const view = Size(1920, 1080);
      expect(off(screen, view, const Offset(0.5, 0.542))!.dy, greaterThan(0.6));
      expect(off(screen, view, const Offset(0.1, 0.1)), isNull);
    });
  });

  test('death', () {
    expect(
      facts('death', 'death', const {
        'ui_death_title': {'text': 'Oh no'},
        'ui_death_continue': {'text': 'Go on', 'textAlpha': 1.0},
        'ui_death_background': {'alpha': 0.6},
        'ui_death_fillForeground': {'alpha': 0.25},
      }),
      {
        'death': {
          'title': 'Oh no',
          'text': 'Go on',
          'fade': 1.0,
          'black': 0.25,
        },
      },
    );
    // Season Two has the title in its picture.
    expect(
      facts('death', 'death', const {
        'ui_death_continue': {'text': 'Go on', 'textAlpha': 0.5},
        'ui_death_background': {'alpha': 0.5},
      }),
      {
        'death': {'text': 'Go on', 'fade': 0.5, 'black': 0.0},
      },
    );
    expect(facts('death', 'death', const {'scene': {}}), isNull);
  });

  group('inventory', () {
    Map<String, Object> icon(double y, String picture, String count) => {
      'x': 0.083,
      'y': y,
      'sx': 0.093,
      'sy': 0.093,
      'bx0': -0.32,
      'by0': -0.32,
      'bx1': 0.32,
      'by1': 0.32,
      'text': count,
      'tex.ui_inventory_icon': picture,
      'tex.ui_inventory_cellSelected': false,
    };

    test('the things and the name of one', () {
      final items = {
        'ui_inventory_icon1': icon(0.337, 'ui_icon_swordWooden', ''),
        'ui_inventory_icon2': {
          ...icon(0.418, 'ui_icon_stick', '4'),
          'tex.ui_inventory_cellSelected': true,
        },
        'ui_inventory_text': {'y': 0.418, 'text': 'Stick', 'textAlpha': 0.7},
      };
      expect(facts('inventory', 'inventory', items), {
        'things#1': {
          'number': 1.0,
          'picture': 'ui_icon_swordWooden',
          'count': 1.0,
          'selected': false,
          'fade': 1.0,
        },
        'things#2': {
          'number': 2.0,
          'picture': 'ui_icon_stick',
          'count': 4.0,
          'selected': true,
          'fade': 1.0,
          'name': 'Stick',
        },
      });
      final at = press('inventory', 'inventory', items, 'things#2')!;
      expect(at.dy, closeTo(0.418, 1e-9));
      expect(press('inventory', 'inventory', items, 'things#3'), isNull);
    });

    test('nothing while the player carries nothing', () {
      expect(facts('inventory', 'inventory', const {'scene': {}}), isNull);
    });
  });

  group('crafting', () {
    test('a recipe of both seasons, from the upper left', () {
      for (final key in [
        (int slot) => 'tex.ui_crafting_recipeHolder${slot + 1}',
        (int slot) =>
            'tex.ui_crafting_recipeHolder1${slot == 0 ? '' : '#$slot'}',
      ]) {
        final got = facts('crafting', 'crafting', {
          'ui_crafting_recipe': {
            'alpha': 0.5,
            // The games fill the lower row first.
            for (var slot = 0; slot < 9; slot++)
              key(slot): slot == 0
                  ? 'ui_icon_stick'
                  : slot == 8
                  ? 'ui_icon_plank'
                  : '',
          },
          'ui_crafting_recipeHeader': const {'text': '"A Sword"'},
        })!;
        expect(got['recipe'], {'title': '"A Sword"', 'fade': 0.5});
        expect(
          [for (var i = 1; i <= 9; i++) got['cells#$i']!['picture']],
          ['', '', 'ui_icon_plank', '', '', '', 'ui_icon_stick', '', ''],
        );
      }
    });

    test('the buttons and the hand', () {
      const items = {
        'ui_crafting_recipeButton': {
          'text': 'Pages',
          'x': 0.826,
          'y': 0.852,
          'sx': 0.093,
          'sy': 0.093,
          'bx0': -1.28,
          'by0': -0.4,
          'bx1': 1.28,
          'by1': 0.4,
        },
        'ui_crafting_cursor': {'x': 0.1, 'y': 0.4, 'text': '2'},
      };
      expect(facts('crafting', 'crafting', items), {
        'buttons#1': {
          'name': 'recipes',
          'label': 'Pages',
          'selected': false,
          'x': 0.826,
          'y': 0.852,
          'fade': 1.0,
        },
        'hand': {'x': 0.1, 'y': 0.4, 'count': 2.0},
      });
      final at = press('crafting', 'crafting', items, 'buttons#1')!;
      expect(at.dx, closeTo(0.826, 1e-9));
      expect(at.dy, closeTo(0.852, 1e-9));
    });
  });
}
