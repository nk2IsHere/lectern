// A look over the border does what the same look does inside Lectern: every kind
// of pass, texture, block and value, over some frames.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:lectern_mod/look.dart' as mod;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_programs/host.dart' as programs;
import 'package:test/test.dart';

import 'program_look_sample.dart';

void main() {
  late List<String> log;
  ProgramLook program(
    mod.Look Function() look, {
    bool Function(String)? hasProgram,
  }) => ProgramLook(
    'sample',
    join: directLook(look),
    folders: sampleFolders,
    log: log.add,
    hasProgram: hasProgram ?? (_) => true,
  );
  setUp(() => log = []);

  test('both forms describe the same frames', () {
    final own = Frames(BuiltInSample()), other = Frames(program(Sample.new));
    for (var i = 0; i < 12; i++) {
      // A cut to another scene, whose colour holds display values.
      final scene = i < 6 ? 'adv_one' : 'adv_two';
      final a = own.next(i, scene), b = other.next(i, scene);
      expect(textOf(b), textOf(a), reason: 'frame $i');
      expect(b.passes.length, greaterThan(4));
    }
    expect(log, isEmpty);
    expect(own.warnings, other.warnings);
    expect(own.warnings, contains('a line of the look'));
  });

  test('a program of its own describes them too', () async {
    final running = await programs.Program.start(
      File('test/programs/sample_look.dart'),
      api: 1,
    );
    final own = Frames(BuiltInSample());
    final other = Frames(
      ProgramLook(
        'sample',
        join: programLook(running.handle),
        folders: sampleFolders,
        log: log.add,
      ),
    );
    for (var i = 0; i < 4; i++) {
      final scene = i < 2 ? 'adv_one' : 'adv_two';
      final a = own.next(i, scene), b = other.next(i, scene);
      expect(textOf(b), textOf(a), reason: 'frame $i');
    }
    expect(log, isEmpty);
    final passes = other.passes as ProgramLookPasses;
    expect(passes.surfaces!.lightOf('adv_one').airEnd, 64);
    passes.leave();
    await running.stop();
    expect(passes.surfaces, isNull);
    // A builder that starts later has the scene as it is too.
    final late = Frames(
      ProgramLook(
        'sample',
        join: programLook(running.handle),
        folders: sampleFolders,
        log: log.add,
      ),
    );
    for (var i = 0; i < 3; i++) {
      final last = late.next(i, 'adv_one').passes.last as RenderPassPlan;
      expect(last.draws.single.pixel, 'post/scene_copy.frag');
    }
    late.passes.close();
    expect(log.single, contains('The app stopped the program.'));
  });

  test('both forms give the surfaces, lights and skies the same values', () {
    final own = Frames(BuiltInSample()), other = Frames(program(Sample.new));
    own.next(0, 'adv_one');
    other.next(0, 'adv_one');
    final a = own.passes.surfaces!, b = other.passes.surfaces!;
    expect((b.blockLights, b.blockShadows, b.reflections), (16, 3, 2));
    for (final t in ['tile_a', 'glass_b', 'water', 'lamp', 'other']) {
      expect(
        textOfValues(b.valuesOfTexture(t)!),
        textOfValues(a.valuesOfTexture(t)!),
      );
    }
    expect(b.lampOfMesh('cone')!.beam, isTrue);
    expect(b.lampOfMesh('other'), isNull);
    final scene = [Float32List(512), Float32List(512)];
    a.lightOf('adv_one').write(scene[0]);
    b.lightOf('adv_one').write(scene[1]);
    expect(scene[1], scene[0]);
    expect(b.lightOf('adv_one').lampsTint, [0.5, 0.25, 1]);
    expect(b.lightOf('adv_one').bounce!.probes, isA<BufferTexture>());
    expect(b.listedLightOf('adv_one').sun, 7);
    expect(b.bakedLightOf('adv_none'), isNull);
    final baked = b.bakedLightOf('adv_one')!;
    expect(baked.key, [0, 1, 0]);
    expect(baked.toward, isNull);
    expect((baked.lampHue, baked.sideOfScene), (-0.25, true));
    expect(b.skyOf('adv_none', displayValues: true), isNull);
    final sky = b.skyOf('adv_one', displayValues: true)!;
    expect(sky.values, a.skyOf('adv_one', displayValues: true)!.values);
    expect(other.passes.grade!.lift, [0.25, 0, 0]);
    expect(other.passes.entry, 'adv_one/1');
    other.next(1, 'adv_two');
    expect((other.passes.grade, other.passes.entry), (null, null));
    // The same object stays until the look gives another one.
    final now = other.passes.surfaces;
    expect(now, isNot(same(b)));
    expect((now! as TableSurfaces).table, same((b as TableSurfaces).table));
    other.next(2, 'adv_two');
    expect(other.passes.surfaces, same(now));
  });

  test('a stage that Lectern lacks costs its passes and no others', () {
    final f = Frames(
      program(Sample.new, hasProgram: (p) => p != 'Sample/wide.comp'),
    );
    final all = Frames(program(Sample.new));
    final less = f.next(0, 'adv_one'), whole = all.next(0, 'adv_one');
    expect(less.passes.length, whole.passes.length - 1);
    expect(f.warnings, contains(contains('Sample/wide.comp')));
  });

  test('a call that throws leaves the numbers of both sides equal', () {
    final own = Frames(BuiltInSample());
    final other = Frames(program(Stumbling.new));
    for (var i = 0; i < 8; i++) {
      final a = own.next(i, 'adv_one'), b = other.next(i, 'adv_one');
      if (i == 2) {
        expect(b.passes.length, a.passes.length - 3);
      } else if (i < 5) {
        expect(textOf(b), textOf(a), reason: 'frame $i');
      } else {
        expect(b.passes.length, a.passes.length + 1);
        final late = b.passes[b.passes.length - 2] as RenderPassPlan;
        expect(late.colors.single.target, 'look.late');
        final draw = late.draws.single;
        expect(draw.pixel, 'Sample/late.frag');
        final read = draw.pixelResources.textures['new']! as TargetTexture;
        expect(read.target, 'look.new');
      }
    }
    expect(log, hasLength(1));
  });

  test('a look with a new text in each frame does not fill the log', () {
    final f = Frames(program(Talking.new));
    for (var i = 0; i < 1000; i++) {
      f.next(i, 'adv_one');
    }
    expect(f.warnings, contains('always the same'));
    expect(f.warnings, hasLength(200));
    expect(log, ['look sample: too many texts, the rest is left out.']);
  });

  test('a look that throws or ends leaves the scene as it is', () {
    final f = Frames(program(Broken.new));
    for (var i = 0; i < 8; i++) {
      final plan = f.next(i, 'adv_one');
      final last = plan.passes.last as RenderPassPlan;
      expect(last.draws.single.pixel, 'post/scene_copy.frag');
    }
    expect(log, hasLength(3));
    expect(log.last, contains('ended after 10'));
    expect((f.passes as ProgramLookPasses).isEnded, isTrue);
    expect(f.passes.surfaces, isNull);
  });

  test('nothing touches the memory of a look that has ended', () {
    final f = Frames(program(Sample.new));
    f.next(0, 'adv_one');
    final passes = f.passes as ProgramLookPasses, had = passes.surfaces!;
    passes.leave();
    // An access to the freed memory throws a StateError.
    expect(had.lightOf('adv_two').sun, 1);
    expect(had.bakedLightOf('adv_one'), isNull);
    expect(had.skyOf('adv_one', displayValues: false), isNull);
    passes.optionsChanged(const {'Sample - Lights': '4'});
    for (var i = 1; i < 4; i++) {
      final plan = f.next(i, i < 2 ? 'adv_one' : 'adv_two');
      final last = plan.passes.last as RenderPassPlan;
      expect(last.draws.single.pixel, 'post/scene_copy.frag');
      expect((passes.surfaces, passes.grade, passes.entry), (null, null, null));
    }
    passes
      ..beforeScene(LookInputs())
      ..leave();
    expect(log, isEmpty);
  });
}

String textOfValues(SurfaceValues v) => jsonEncode([
  v.listed, v.shipped, v.glows, v.metalness, v.brightRoughness, //
  v.darkRoughness, v.relief, v.inverted, v.subsurface, v.emissive,
  v.emissiveFrom, v.emissiveArea, v.steps, v.hidden, v.mixed, v.sky.name,
  v.lamplight, v.dust, v.nearer, v.lower,
  v.water?.depth, v.water?.streams, v.water?.glitter,
  v.glass?.reflectance, v.glass?.shadow, v.lamp?.colour, v.lamp?.at,
]);
