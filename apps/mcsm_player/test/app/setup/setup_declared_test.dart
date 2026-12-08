// The setup's estimates, seasons and options from the base declarations,
// with the measured values that the setup held as constants before.
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/setup/setup_data.dart';
import 'package:mcsm_player/src/app/setup/setup_estimate.dart';
import 'package:mcsm_player/src/app/setup/setup_texts.dart';

void main() {
  test('the estimates of each season and option', () {
    for (final (season, base, female, own) in [
      (
        1,
        (10520000000, 8680000000, 5200000000, 4.6, 12.7),
        (9950000000, 3210000000, 5200000000, 4.1, 18.6),
        (4.8, 2100000000, 3000000000),
      ),
      (
        2,
        (11980000000, 8480000000, 6600000000, 21.2, 3.2),
        (10850000000, 1830000000, 6600000000, 14.1, 7.6),
        (12.6, 3300000000, 10100000000),
      ),
    ]) {
      for (final (option, v) in [(null, base), ('female', female)]) {
        final e = optionEstimate(season, option);
        expect(
          (
            e.overlayBytes,
            e.balancedBytes,
            e.balanceBytes,
            e.overlayMinutes,
            e.balanceMinutes,
          ),
          v,
          reason: '$season $option',
        );
      }
      final s = seasonEstimate(season);
      expect((s.firstMinutes, s.stagingBytes, s.buildBytes), own);
    }
    expect(spareBytes, 2500000000);
    expect(overlayMinutesOf(2, first: true), 12.6);
    expect(overlayMinutesOf(1, option: 'female'), 4.1);
    expect(balanceMinutesOf(2, options: const ['female']), 7.6);
    expect(seasonBytesOf(1, options: const ['female']), (
      before: 10520000000 + 9950000000,
      after: 8680000000 + 3210000000,
    ));
  });

  test('the seasons, their episodes and the options', () {
    expect(declaredSeasons(), [1, 2]);
    expect([seasonName(1), seasonName(2)], ['Season One', 'Season Two']);
    expect((episodeCountOf(1), episodeCountOf(2)), (8, 5));
    expect(plannedEpisodes(const [2]), [for (var e = 1; e <= 5; e++) 'ep20$e']);
    expect([for (final o in setupOptions()) o.option], ['female']);
    expect(defaultSetupOptions(), {'female'});
    expect(baseOption()?.label, 'Male Jesse');
    expect(setupOverlayOf('ep203_female'), (
      episode: 'ep203',
      option: 'female',
    ));
    expect(setupOverlay('ep203', 'female'), 'ep203_female');
    expect(episodePlace('ep203_female'), (season: 2, number: 3));
    expect(numberWords(8), 'eight');
  });

  test('the texts of the options read as before', () {
    final female = setupOption('female');
    expect(
      playableText(baseOf(female)),
      'You can play this episode as the male Jesse.',
    );
    expect(
      laterText([female]),
      "You can play this episode as the male Jesse. The female Jesse's "
      'version is converted later.',
    );
    expect(
      seasonSizeText(1, 12e9.toInt(), options: [female]),
      'Its eight episodes for both Jesses take 12 GB.',
    );
    expect(
      progressText(
        episodes: 13,
        made: 5,
        options: {female: 3},
        spent: Duration.zero,
      ),
      '5 of 13 episodes made for the male Jesse and 3 of 13 for the female '
      'Jesse.',
    );
    expect(SetupSeasons.values.map((s) => s.label), ['Both', 'One', 'Two']);
    expect(SetupSeasons.byName('two'), SetupSeasons.only(2));
    expect(SetupSeasons.only(1).name, 's1');
    expect(ReadyCheck.season(2).label, 'Season Two opens');
  });
}
