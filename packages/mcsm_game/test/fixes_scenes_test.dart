import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

/// The Lua of Original Game Fixes that corrects single scenes, their builds
/// and cameras, over stand-ins for the functions of the game.
void main() {
  late Harness h;

  /// Runs the mod's file [name] as `Mod.Require` does.
  void fix(String name) {
    h.vm.globals.set(
      'source',
      File('${mcsmRepo()}/mods/fixes/$name').readAsStringSync(),
    );
    h.run('assert(load(source, "=$name"))(nil, Mod)');
    expect(h.log, isEmpty);
  }

  List<String> run(String lua) {
    h.out.clear();
    h.run(lua);
    expect(h.log, isEmpty);
    return [...h.out];
  }

  setUp(() {
    h = Harness()..bindMods();
    h.run('''
      ticks = {}
      Mod = { EveryTick = function(f) ticks[#ticks + 1] = f end, Require = requireOf("fixes") }
      function tick() for _, f in ipairs(ticks) do f() end end
      function AgentGetName(a) return a.name end
    ''');
  });

  test('a camera that turns with the player looks at Jesse on each visit', () {
    h.run('''
      shown = { name = "cam_nav_gate" }
      function AgentGetScene() return "scene" end
      function SceneGetCamera() return shown end
      function Trigger_OnEnterCamera(trigger, other)
        if not other then shown = trigger.camera end
      end
      function ReticleCameraControl_Reset() rec("reset") end
      pan = { camera = { name = "cam_nav_180", bPanCam = true } }
      still = { camera = { name = "cam_nav_gate" } }
    ''');
    fix('s2/scripts/Minecraft2Trigger.lua');
    expect(run('Trigger_OnEnterCamera(pan)'), ['reset']);
    // The area of the camera that shows already, and one that does not turn.
    expect(
      run('Trigger_OnEnterCamera(pan) Trigger_OnEnterCamera(still)'),
      isEmpty,
    );
    expect(run('Trigger_OnEnterCamera(pan, "Petra")'), isEmpty);
    expect(run('Trigger_OnEnterCamera(pan)'), ['reset']);
  });

  group('the free build', () {
    setUp(() {
      h.run('''
        building = false
        function Game_ModeIsOnStack() return building end
        function GetTotalTime() return 0 end
        function Build_OnRollOn() end
        function Build_OnRollOff() end
        function Build_OnComplete() rec("complete") end
        function EngineAddOnAgentSetupCallback(f) setup = f end
        function PropertyHasGlobal(p, k) return p[k] == true end
        function PropertyAddKeyCallback(_, _, f) changed = f end
        function ContainerToTable(c) return #c > 0 and c or nil end
        function ContainerInsertElement(c, v) c[#c + 1] = v end
        statue = { name = "statue", hidden = true, blocks = {},
          mProps = { ["freeBuild.prop"] = true }, ["Group - Hidden Children"] = { "block_1" } }
        function find(a) return a == "statue" and statue or a end
        function AgentExists(a) return a == "statue" end
        function AgentIsHidden(a) return find(a).hidden end
        function AgentHide(a, on) find(a).hidden = on end
        function AgentGetProperty(a, k) return find(a)[k] end
        function AgentGetChildren(a) return find(a).blocks end
        function block(name)
          table.insert(statue.blocks,
            { name = name, hidden = false, mProps = { ["build_renderable.prop"] = true } })
          changed()
        end
        function show()
          local names = {}
          for _, b in ipairs(statue.blocks) do if not b.hidden then names[#names + 1] = b.name end end
          rec(table.concat(names, " "), table.concat(statue["Group - Hidden Children"], " "))
        end
      ''');
      fix('s2/scripts/Build.lua');
    });

    test('is finished only while it is open', () {
      expect(run('Build_OnComplete()'), isEmpty);
      expect(run('building = true Build_OnComplete()'), ['complete']);
    });

    test('hides the blocks that a reload makes under a hidden statue', () {
      expect(
        run('setup(statue) block("block_1") block("block_2") tick() show()'),
        [' block_1 block_2'],
      );
      expect(run('statue.hidden = false block("block_3") tick() show()'), [
        'block_3 block_1 block_2',
      ]);
      expect(run('statue.hidden = true tick() show()'), [
        ' block_1 block_2 block_3',
      ]);
    });
  });

  test('a hit on the magma golem has the effects of a hit', () {
    h.run('''
      function UnderneathRomeoChallenge_Stage1Damaged() rec("damaged") end
      function weapon(owner)
        return { owner = { name = owner }, PlayHitFx = function() rec("hit") end }
      end
    ''');
    fix('s2/scripts/UnderneathRomeoChallenge.lua');
    expect(
      run('''
        UnderneathRomeoChallenge_Stage1Damaged({}, weapon("Jesse"))
        UnderneathRomeoChallenge_Stage1Damaged({}, weapon("IronGolemMagma1"))
      '''),
      ['hit', 'damaged', 'damaged'],
    );
  });

  test('the courtyard of the storm has its bridge where the scene has it', () {
    h.run('''
      function AgentExists(a) return agents[a] ~= nil end
      function AgentGetRuntimeProperties(a) return agents[a] end
      function PropertyRemove(p, k) p[k] = nil end
      -- The logic of a new part of the episode is there after the scene.
      function LogicGet() return logic.member end
      function Game_NewScene() logic = { member = member } end
      function Game_SetSceneDialog(dialog) rec(dialog) end
      function EllieCourtyard()
        logic = nil
        agents = { obj_bridgeEllieCourtyardC = { ["Scene: Location Info"] = "sunk", other = 1 } }
        Game_NewScene()
        if LogicGet("2 - Recently Recruited Member") == "ellie" then
          Game_SetSceneDialog("env_ellieCourtyard_witherstorm.dlog")
        end
        local c = agents.obj_bridgeEllieCourtyardC
        rec(tostring(c["Scene: Location Info"]), c.other)
      end
    ''');
    fix('s1/scripts/EllieCourtyard.lua');
    expect(
      run('member = "" EllieCourtyard() member = "ellie" EllieCourtyard()'),
      ['sunk 1', 'env_ellieCourtyard_witherstorm.dlog', 'nil 1'],
    );
  });

  group("the headset's music", () {
    const volume = 'Sound Event Emitter - Volume';
    setUp(() {
      h.run('''
        props, at = { ["$volume"] = 0.5 }, 0
        function AgentExists() return true end
        function AgentGetScene() return "scene" end
        function SceneGetCamera() return "camera" end
        function AgentGetWorldPos(a) return a == "camera" and at or 0 end
        function VectorDistance(a, b) return math.abs(a - b) end
        function AgentGetRuntimeProperties() return props end
        function PropertyExists(p, k) return p[k] ~= nil end
        function PropertyGet(p, k) return p[k] end
        function PropertySet(p, k, v) p[k] = v end
        function GetFrameTime() return 1 / 60 end
        function SaveGameToBundle() rec("save", props["$volume"]) end
        function view(place, frames)
          at = place
          for _ = 1, frames do tick() end
          rec(string.format("%.2f", props["$volume"]))
        end
      ''');
      fix('s1/scripts/BadlandsTownExcavated.lua');
    });

    test('is silent in the lab and back in the town', () {
      expect(
        run('view(320, 9) view(4, 3) view(4, 9) view(320, 2) view(320, 9)'),
        ['0.50', '0.33', '0.00', '0.00', '0.50'],
      );
    });

    test('has the volume of the scene in a save and after a chore', () {
      expect(run('view(4, 20) SaveGameToBundle("a") view(4, 1)'), [
        '0.00',
        'save 0.5',
        '0.00',
      ]);
      expect(run('props["$volume"] = 0.25 view(4, 1) view(320, 20)'), [
        '0.00',
        '0.25',
      ]);
    });
  });

  test("the free walk's music rises from the level of the piece before", () {
    const volume = 'Sound Music - Volume';
    h.run('''
      props = { ["$volume"] = 0.3 }
      function AgentExists() return true end
      function AgentGetRuntimeProperties() return props end
      function PropertyExists(p, k) return p[k] ~= nil end
      function PropertyGet(p, k) return p[k] end
      function PropertySet(p, k, v) p[k] = v end
      function GetFrameTime() return 0.5 end
      function SaveGameToBundle() rec("save", props["$volume"]) end
      function play(frames)
        for _ = 1, frames do tick() end
        rec(string.format("%.2f", props["$volume"]))
      end
    ''');
    fix('s2/scripts/BeaconTown.lua');
    // The game's own volume stays.
    expect(run('play(9)'), ['0.30']);
    expect(run('props["$volume"] = 0.067 play(1) play(20) play(20) play(9)'), [
      '0.07',
      '0.14',
      '0.30',
      '0.30',
    ]);
    // Another volume of the game in between, and a save.
    expect(run('props["$volume"] = 0.067 play(9) props["$volume"] = 0.4'), [
      '0.09',
    ]);
    expect(run('play(9)'), ['0.40']);
    expect(run('props["$volume"] = 0.067 play(9) SaveGameToBundle()'), [
      '0.09',
      'save 0.30000001192093',
    ]);
  });

  test('the focus of a quick cut goes at once to somebody who comes in', () {
    h.run('''
      frame = 0
      function GetTotalTime() return time end
      function GetFrameNumber() return frame end
      function CutDetector_GetCamera() return camera end
      function LensKit_ResetAutoFocus() rec("reset") end
      function LensKit_DoAutofocus(_, _, _, slowly) rec(time, tostring(slowly)) end
      function Mod.Option() return quick end
      function cut(to, at) camera, time = to, at LensKit_ResetAutoFocus() end
      function look(at)
        frame, time = frame + 1, at
        LensKit_DoAutofocus(camera, 1, 2, true)
      end
    ''');
    fix('s1/scripts/CameraLens.lua');
    // The game shows the shot of another camera a twelfth of a second later.
    expect(run('quick = true cut("cam_b", 10) look(10.0625) look(10.125)'), [
      'reset',
      '10.0625 false',
      '10.125 true',
    ]);
    // It looks a frame after a cut within the camera, and finds who comes in in
    // the frame after that late.
    expect(
      run('cut("cam_b", 11) look(11.0078125) look(11.015625) look(11.0625)'),
      ['reset', '11.0078125 true', '11.015625 false', '11.0625 true'],
    );
    expect(run('quick = false cut("cam_c", 12) look(12.0625)'), [
      'reset',
      '12.0625 true',
    ]);
  });
}
