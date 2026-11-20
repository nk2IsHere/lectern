import 'package:mcsm_tool/src/slice/slice_job.dart';
import 'package:test/test.dart';

void main() {
  test('Lua-named props, chores and dialogs, bare or with their extension', () {
    final files = {
      'project_audio.prop',
      'ui_dialog_timer.chore',
      'ui_text.dlog',
      'x.prop',
    };
    expect(
      luaNamedFiles([
        'project_audio',
        'ui_dialog_timer',
        'ui_text.dlog',
        'x.lua',
        'nothing',
        'a.b',
      ], files.contains),
      {'project_audio.prop', 'ui_dialog_timer.chore', 'ui_text.dlog'},
    );
  });

  test(
    'Lua-named animations and input maps, bare or with their extension (4d2)',
    () {
      final files = {'ui_action_arrowCurved.anm', 'Dialog.imap', 'Button.imap'};
      expect(
        luaNamedFiles([
          'ui_action_arrowCurved.anm',
          'Dialog',
          'Button.imap',
          'x.anm',
        ], files.contains),
        {'ui_action_arrowCurved.anm', 'Dialog.imap', 'Button.imap'},
      );
    },
  );

  // The Shader* texture calls name textures in Lua: Reticle.lua's
  // ui_reticle_actionTriggerRight_keyboard, Inventory.lua's
  // ui_inventory_hintInputMouse.d3dtx and the item icon default ui_X.d3dtx.
  test('Lua-named textures, bare or with their extension', () {
    final files = {
      'ui_reticle_actionTriggerRight_keyboard.d3dtx',
      'ui_inventory_hintInputMouse.d3dtx',
    };
    expect(
      luaNamedFiles([
        'ui_reticle_actionTriggerRight_keyboard',
        'ui_inventory_hintInputMouse.d3dtx',
      ], files.contains),
      files,
    );
  });

  // Episode.lua's Inventory_InitItem names each item's mesh, which
  // Crafting.lua puts on the table's slot with SetD3DMeshOnAgent.
  test('Lua-named meshes, bare or with their extension', () {
    final files = {'obj_stickCrafting.d3dmesh', 'obj_bone.d3dmesh'};
    expect(
      luaNamedFiles([
        'obj_stickCrafting',
        'obj_bone.d3dmesh',
        'obj_none',
      ], files.contains),
      files,
    );
  });

  // Lua switches a scene's walk boxes by name: Ep104's maze dialog runs
  // SceneSetWalkBoxes("adv_farlandsMaze.scene", "adv_farlandsMazeTop.wbox").
  test('Lua-named walk boxes, bare or with their extension', () {
    final files = {
      'adv_farlandsMazeTop.wbox',
      'adv_wildernessCombatEnemy.wbox',
    };
    expect(
      luaNamedFiles([
        'adv_farlandsMazeTop.wbox',
        'adv_wildernessCombatEnemy',
      ], files.contains),
      files,
    );
  });

  test('Lua-built families: a long constant plus a short suffix ('
      '"ui_action_promptShowKeyboard" .. dir)', () {
    final files = [
      'ui_action_promptShowKeyboardUp.chore',
      'ui_action_promptShowKeyboardQ.chore',
      'ui_action_promptKeyboardDown.d3dmesh',
      'ui_action_promptKeyboardDown.d3dtx',
      'ui_action_promptShowKeyboardUp_with_underscores.chore',
      'ui_dialog_timer.chore',
    ];
    expect(
      luaFamilyFiles([
        'ui_action_promptShowKeyboard',
        'ui_action_promptKeyboard',
        'ui_dialog', // too short: no family
      ], files),
      {
        'ui_action_promptShowKeyboardUp.chore',
        'ui_action_promptShowKeyboardQ.chore',
        'ui_action_promptKeyboardDown.d3dmesh',
      },
    );
  });

  test('Lua-built Text2 image tags: "<ui_legend_" .. button .. ".d3dtx" '
      '(the legend\'s button glyphs)', () {
    final files = [
      'ui_legend_faceButtonDown.d3dtx',
      'ui_legend_faceButtonLeft.d3dtx',
      'ui_legend_shoulderButtonRight.d3dtx',
      'ui_legend_faceButtonLeft.prop',
      'ui_legend_a_b.d3dtx',
      'ui_legendButton_button.d3dtx',
    ];
    expect(luaTagTextures(['<ui_legend_', '<', '<Project>', 'ui_x'], files), {
      'ui_legend_faceButtonDown.d3dtx',
      'ui_legend_faceButtonLeft.d3dtx',
      'ui_legend_shoulderButtonRight.d3dtx',
    });
  });

  test('a character\'s textures around a constant (Ep203\'s '
      'PlayerChoice_SetClothesTexture("Jesse", "jessePrison202", true))', () {
    final files = [
      'skM1_jessePrison202_clothes.d3dtx',
      'skM1_jessePrison202_clothesA.d3dtx',
      'skM1_jessePrison202_clothesF.d3dtx',
      'skM1_prisonerTrustee_clothes.d3dtx',
      'skM1_jessePrison202_clothesA.d3dmesh',
      'skM1_stellaTrustee_clothes.d3dtx',
      'skM1_jessePrison202_clothesAIronChestplate.d3dtx',
    ];
    expect(
      luaCharacterTextures([
        'jessePrison202',
        'prisonerTrustee',
        'x.d3dtx',
      ], files),
      {
        'skM1_jessePrison202_clothes.d3dtx',
        'skM1_jessePrison202_clothesA.d3dtx',
        'skM1_jessePrison202_clothesF.d3dtx',
        'skM1_prisonerTrustee_clothes.d3dtx',
      },
    );
  });

  test('Lua-built dialogs: a constant plus a number (Credits.lua\'s '
      '"ui_credits" .. episodeNumber)', () {
    final files = [
      'ui_credits101.dlog',
      'ui_credits108.dlog',
      'ui_credits108_english.landb',
      'ui_creditsExtra.dlog',
      'env_arenaWalls.dlog',
    ];
    expect(luaNumberedDialogs(['ui_credits', 'env_arenaWalls'], files), {
      'ui_credits101.dlog',
      'ui_credits108.dlog',
    });
  });

  test('Lua-built families by prefix (the alternate meshes of a prompt '
      'icon)', () {
    final f = luaFamilies(
      ['ui_action_promptShowKeyboard', 'ui_action_promptKeyboard'],
      [
        'ui_action_promptKeyboardQ.d3dmesh',
        'ui_action_promptKeyboardE.d3dmesh',
        'ui_action_promptShowKeyboardUp.chore',
      ],
    );
    expect(f['ui_action_promptkeyboard'], {
      'ui_action_promptKeyboardQ.d3dmesh',
      'ui_action_promptKeyboardE.d3dmesh',
    });
    expect(f['ui_action_promptshowkeyboard'], {
      'ui_action_promptShowKeyboardUp.chore',
    });
  });

  test('Lua-built names by string.format: a narrow pattern takes its matches, '
      'a broad one is narrowed by the script\'s constants and the dialogs\' '
      'literals', () {
    final files = [
      'skM1_craftingBottom.chore',
      'skM1_craftingTopRightRemoval.chore',
      'skM1_craftingCreateItem.chore',
      'skM1_itemPlacement14.chore',
      'skM1_anvilPlacement12Removal.chore',
      'skM1_anvilPlacement12.chore',
      for (var i = 0; i < 70; i++) 'skM1_idle_extra$i.chore',
      'skM1_craftingBottom.anm',
    ];
    final got = luaFormatFiles([
      ('skM1_crafting%s.chore', const <String>[]),
      ('skM1_%s%s.chore', const ['ItemPlacement', 'anvilPlacement', 'x']),
      ('%s.prop', const <String>[]),
    ], files);
    expect(got, {
      'skM1_craftingBottom.chore',
      'skM1_craftingTopRightRemoval.chore',
      'skM1_craftingCreateItem.chore',
      'skM1_itemPlacement14.chore',
      'skM1_anvilPlacement12Removal.chore',
      'skM1_anvilPlacement12.chore',
    });
  });
}
