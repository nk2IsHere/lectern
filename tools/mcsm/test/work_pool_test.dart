import 'dart:typed_data';

import 'package:mcsm_tool/src/work_pool.dart';
import 'package:telltale/telltale.dart' show TelltaleFormatError;
import 'package:test/test.dart';

const Map<String, PoolWork> _work = {'echo': _echo, 'fail': _fail};

PoolOutput _echo(PoolContext c, PoolJob job) {
  final i = job.args! as int;
  return PoolOutput(
    [
      ('f$i', Uint8List.fromList([...job.inputs.single, i])),
    ],
    (i, c.setup, c.memo[#shared]),
  );
}

PoolOutput _fail(PoolContext c, PoolJob job) => job.args == 0
    ? throw TelltaleFormatError('bad data')
    : throw StateError('broken');

void main() {
  for (final workers in [0, 3]) {
    test(
      '$workers workers give each output in the order of the jobs',
      () async {
        final pool = await WorkPool.start('setup', _work, workers: workers);
        pool.share(#shared, 'shared');
        final got = <Object?>[];
        await pool.run(
          40,
          (i) => PoolJob('echo', [
            Uint8List.fromList([7]),
          ], i),
          (i, out, error, stack) {
            expect(error, isNull);
            expect(out!.files.single.$1, 'f$i');
            expect(out.files.single.$2, [7, i]);
            got.add(out.value);
          },
        );
        expect(got, [for (var i = 0; i < 40; i++) (i, 'setup', 'shared')]);
        await pool.close();
      },
    );

    test('$workers workers carry a job\'s failure to its turn', () async {
      final pool = await WorkPool.start(null, _work, workers: workers);
      final errors = <Object?>[];
      await pool.run(
        3,
        (i) =>
            i == 2 ? throw StateError('no job') : PoolJob('fail', const [], i),
        (i, out, error, stack) => errors.add(error),
      );
      expect((errors[0]! as TelltaleFormatError).message, 'bad data');
      expect('${errors[1]}', 'Bad state: broken');
      if (workers > 0) expect(errors[1], isA<PoolFailure>());
      expect('${errors[2]}', 'Bad state: no job');
      await pool.close();
    });
  }
}
