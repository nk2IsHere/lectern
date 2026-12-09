// The estimates of the space and the time of a conversion. The time left
// replays `tool_lines/workstation_conversion.log`, a first conversion of
// both seasons with female Jesse, their balances and 4 Parallel Tasks on
// the workstation. A line with `@<seconds>` has its time since the tool
// started. The other lines take times between those of the lines around
// them.
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/setup/setup_data.dart';
import 'package:mcsm_player/src/app/setup/setup_estimate.dart';
import 'package:mcsm_player/src/app/setup/setup_progress.dart';

/// The lines of [name] in `tool_lines/` and the seconds of each since the
/// tool started.
List<(double, String)> timedLines(String name) {
  final raw = File('test/app/setup/tool_lines/$name.log').readAsLinesSync();
  final at = List<double?>.filled(raw.length, null);
  final lines = <String>[];
  for (final (i, l) in raw.indexed) {
    final m = RegExp(r'^@(\d+) (.*)$').firstMatch(l);
    at[i] = m == null ? (i == 0 ? 0 : null) : double.parse(m[1]!);
    lines.add(m?[2] ?? l);
  }
  var last = 0;
  for (var i = 1; i < raw.length; i++) {
    if (at[i] == null && i < raw.length - 1) continue;
    at[i] ??= at[last]!;
    for (var k = last + 1; k < i; k++) {
      at[k] = at[last]! + (at[i]! - at[last]!) * (k - last) / (i - last);
    }
    last = i;
  }
  return [for (final (i, l) in lines.indexed) (at[i]!, l)];
}

/// The estimate of each 20 seconds of the replay of [name] with [jobs]
/// runs at once, as the setup takes the pace from the overlays made, by
/// the minutes since the start.
Map<double, Duration> replay(String name, {required int jobs}) {
  final start = DateTime(2026, 12, 7, 19, 14, 44);
  var now = start;
  final p = ToolProgress(
    plannedEpisodes(const [1, 2]),
    options: const ['female'],
    balances: const [1, 2],
    now: () => now,
  );
  var minutes = 0.0, base = 0.0;
  final out = <double, Duration>{};
  void look() {
    for (final t in p.madeTimes) {
      minutes += t.minutes;
      base += t.base;
    }
    p.madeTimes.clear();
    final c = SetupConversion(
      episodes: p.episodes.values.toList(),
      balances: p.balances,
    );
    out[now.difference(start).inSeconds / 60] =
        estimateLeft(
          c,
          paceAt(minutes, base, c.episodes, now),
          now,
          jobs: jobs,
        ) ??
        Duration.zero;
  }

  for (final (s, l) in timedLines(name)) {
    final t = start.add(Duration(milliseconds: (s * 1000).round()));
    while (now.add(const Duration(seconds: 20)).isBefore(t)) {
      now = now.add(const Duration(seconds: 20));
      look();
    }
    now = t;
    p.take(l);
    look();
  }
  return out;
}

void main() {
  group('the time left', () {
    // The tool ends with S2's balance.
    final lines = timedLines('workstation_conversion');
    final end = lines.last.$1 / 60;
    final firstBalanced =
        lines.firstWhere((l) => l.$2 == 's1: balanced').$1 / 60;
    final left = replay('workstation_conversion', jobs: 4);

    test("follows the workstation's real time with 4 Parallel Tasks", () {
      for (final MapEntry(key: t, value: d) in left.entries) {
        final real = end - t;
        // The S2 overlays made beside S1's balance took about twice the
        // minutes of those made after it. The estimate stays high until they
        // are made.
        expect(
          (d.inSeconds / 60 - real).abs(),
          lessThanOrEqualTo(real * 0.3 + (t < firstBalanced ? 8 : 20)),
          reason: 'at $t min the estimate is $d, the real time $real min',
        );
      }
      // The replayed conversion made S1's later episodes after Ep201. The
      // estimate follows the tool's order now, which starts them after
      // Ep101, about 4 minutes sooner done with 4 tasks.
      expect(left[0]!.inMinutes, inInclusiveRange(74, 92));
    });

    test('moves without jumps', () {
      final ts = left.keys.toList()..sort();
      for (var i = 1; i < ts.length; i++) {
        final up = left[ts[i]]! - left[ts[i - 1]]!;
        expect(
          up,
          lessThanOrEqualTo(const Duration(minutes: 3)),
          reason: 'from ${ts[i - 1]} to ${ts[i]} min',
        );
        expect(
          -up,
          lessThanOrEqualTo(const Duration(minutes: 8)),
          reason: 'from ${ts[i - 1]} to ${ts[i]} min',
        );
      }
    });

    test('one task adds up the minutes of every overlay and balance', () {
      double m(int s, [String? o]) => optionEstimate(s, o).overlayMinutes!;
      final all =
          seasonEstimate(1).firstMinutes! +
          seasonEstimate(2).firstMinutes! +
          7 * m(1) +
          8 * m(1, 'female') +
          4 * m(2) +
          5 * m(2, 'female') +
          balanceMinutesOf(1, options: const ['female']) +
          balanceMinutesOf(2, options: const ['female']);
      expect(
        replay('workstation_conversion', jobs: 1)[0]!.inSeconds,
        closeTo(all * 60, 1),
      );
    });

    test('a slow step counts down, then holds', () {
      final p = ToolProgress(
        plannedEpisodes(const [2]),
        now: () => DateTime(2026),
      )..take('progress: 1/5 ep201_male slicing');
      Duration at(int m) => estimateLeft(
        SetupConversion(episodes: p.episodes.values.toList()),
        null,
        DateTime(2026).add(Duration(minutes: m)),
      )!;
      expect(at(0) - at(10), const Duration(minutes: 10));
      expect(at(18), at(60));
    });
  });

  group('the runs of the tool', () {
    test('new seasons first, then each episode with its female Jesse', () {
      final runs = runsOf(episodesOf(const [1, 2], options: const ['female']));
      expect(
        [for (final r in runs.take(3)) (r.season, r.first)],
        [(1, true), (2, true), (1, false)],
      );
      expect(runs[2].parts.length, 1);
      expect(runs[3].parts.length, 2);
      expect(runs.length, 2 + 13);
    });

    test('the first episodes go side by side with more than one task', () {
      final firsts = [
        for (final e in episodesOf(const [1, 2]))
          if (e.number == 1) e,
      ];
      final c = SetupConversion(episodes: firsts);
      Duration left(int jobs) =>
          estimateLeft(c, 1, DateTime(2026), jobs: jobs)!;
      expect(
        left(1).inSeconds,
        ((seasonEstimate(1).firstMinutes! + seasonEstimate(2).firstMinutes!) *
                60)
            .round(),
      );
      expect(left(4).inSeconds, (seasonEstimate(2).firstMinutes! * 60).round());
      // Both loose stagings at once beside both overlays.
      final apart = spaceOf(firsts, jobs: 1),
          together = spaceOf(firsts, jobs: 4);
      expect(apart.staging, seasonEstimate(2).buildBytes!);
      expect(
        together.staging,
        seasonEstimate(1).buildBytes! + seasonEstimate(2).buildBytes!,
      );
    });

    test("each season's runs stage beside its first episode and are put in "
        'place once it is made', () {
      SetupConversion c(List<String> overlays) => SetupConversion(
        episodes: [
          for (final e in episodesOf(const [1, 2]))
            if (overlays.contains(e.overlay)) e,
        ],
      );
      double minutes(SetupConversion c, {int jobs = 4}) =>
          estimateLeft(c, 1, DateTime(2026), jobs: jobs)!.inSeconds / 60;
      final s1 = optionEstimate(1).overlayMinutes!;
      final s2 = optionEstimate(2).overlayMinutes!;
      final first1 = seasonEstimate(1).firstMinutes!;
      final first2 = seasonEstimate(2).firstMinutes!;
      final stage = stepStart[ConvertStep.saved]!;
      // Ep102 is staged beside Ep101 and put in place once Ep101 is made.
      expect(minutes(c(['ep101', 'ep102', 'ep201'])), closeTo(first2, 0.02));
      expect(
        minutes(c(['ep101', 'ep102'])),
        closeTo(max(first1, stage * s1) + (1 - stage) * s1, 0.02),
      );
      // Ep202 is staged beside Ep201, which it outlasts.
      expect(minutes(c(['ep101', 'ep201', 'ep202'])), closeTo(s2, 0.02));
      // Two tasks leave none for a stage beside both first episodes. The
      // task of S1's first episode stages it once that is made.
      expect(
        minutes(c(['ep101', 'ep201', 'ep202']), jobs: 2),
        closeTo(first1 + s2, 0.02),
      );
      // Three tasks stage one slice. The other waits for a task.
      expect(
        minutes(c(['ep101', 'ep201', 'ep202', 'ep203']), jobs: 3),
        closeTo(first1 + s2, 0.02),
      );
      // One task makes them one after the other.
      expect(
        estimateLeft(
              c(['ep101', 'ep102', 'ep201']),
              1,
              DateTime(2026),
            )!.inSeconds /
            60,
        closeTo(
          seasonEstimate(1).firstMinutes! +
              seasonEstimate(2).firstMinutes! +
              s1,
          0.02,
        ),
      );
    });

    test('a staged slice has its putting in place left', () {
      final p = ToolProgress(
        plannedEpisodes(const [2]),
        now: () => DateTime(2026),
      )..take('progress: 0/5 ep202_male staged');
      final e = p.episodes['ep202']!;
      expect(e.base.state, ConvertState.waiting);
      expect(e.base.progress, stepStart[ConvertStep.saved]);
      expect(p.working, isEmpty);
      final c = SetupConversion(
        episodes: [
          const SetupEpisode('ep201', base: SetupPart.made),
          e,
        ],
      );
      expect(
        estimateLeft(c, 1, DateTime(2026), jobs: 4)!.inSeconds / 60,
        closeTo(
          (1 - stepStart[ConvertStep.saved]!) *
              optionEstimate(2).overlayMinutes!,
          0.02,
        ),
      );
    });

    test('the stages beside a first episode hold their staging', () {
      final eps = [
        for (final e in episodesOf(const [2]))
          if (e.number <= 2) e,
      ];
      final one = episodeBytesOf(2);
      final build = seasonEstimate(2).buildBytes!;
      final staging = seasonEstimate(2).stagingBytes!;
      expect(spaceOf(eps, jobs: 4).staging, one + build + staging - 2 * one);
      // With one task nothing is staged beside it.
      expect(spaceOf(eps, jobs: 1).staging, max(build - one, staging));
    });

    test('a continued conversion has only what is not made', () {
      final eps = episodesOf(const [1, 2], options: const ['female'])
        ..[0] = const SetupEpisode('ep101', base: SetupPart.made)
        ..[8] = const SetupEpisode(
          'ep201',
          base: SetupPart.made,
          options: {'female': SetupPart.made},
        );
      final runs = runsOf(eps);
      expect(runs.any((r) => r.first), isFalse);
      expect(runs.length, 11);
    });
  });

  group("the seasons' balances", () {
    const waiting = {1: SetupPart(), 2: SetupPart()};
    List<SetupEpisode> made() => [
      for (final e in episodesOf(const [1, 2], options: const ['female']))
        SetupEpisode.made(e.overlay, options: const ['female']),
    ];
    double bal(int s) => balanceMinutesOf(s, options: const ['female']);

    test('the balances of made episodes run one after the other', () {
      final c = SetupConversion(episodes: made(), balances: waiting);
      expect(
        estimateLeft(c, 1, DateTime(2026), jobs: 4)!.inSeconds,
        ((bal(1) + bal(2)) * 60).round(),
      );
      expect(c.finished, isFalse);
    });

    test("Season One's balance goes beside Season Two's runs", () {
      final eps = made();
      for (var i = 0; i < eps.length; i++) {
        if (eps[i].season == 2 && eps[i].number > 1) {
          eps[i] = SetupEpisode(
            eps[i].overlay,
            options: const {'female': SetupPart()},
          );
        }
      }
      final runs = estimateLeft(
        SetupConversion(episodes: eps),
        1,
        DateTime(2026),
        jobs: 4,
      )!;
      final both = estimateLeft(
        SetupConversion(episodes: eps, balances: waiting),
        1,
        DateTime(2026),
        jobs: 4,
      )!;
      // The runs of Season Two outlast Season One's balance.
      expect(runs.inMinutes, greaterThan(bal(1)));
      expect(both.inSeconds, runs.inSeconds + (bal(2) * 60).round());
    });

    test('the space of a balance is its peak beside the folder', () {
      final need = spaceNeed(made(), jobs: 4, balances: waiting);
      final one = seasonBytesOf(1, options: const ['female']);
      expect(
        need,
        [
              balancePeakOf(1, options: const ['female']),
              balancePeakOf(2, options: const ['female']) -
                  (one.before - one.after),
            ].reduce((a, b) => a > b ? a : b) +
            spareBytes,
      );
      final done = {1: SetupPart.made, 2: SetupPart.made};
      expect(spaceNeed(made(), jobs: 4, balances: done), 0);
    });
  });
}
