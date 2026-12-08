// The base declarations against the setup's constants and the player's
// season and Jesse texts: each value must come out the same.
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/setup/setup_data.dart';
import 'package:mcsm_player/src/app/setup/setup_estimate.dart';

void main() {
  final d = Declarations.read(root: mcsmRepo()!);
  DeclaredEstimate of({String? season, String? option}) =>
      d.estimates.where((e) => e.season == season && e.option == option).single;

  for (final (n, id) in [(1, 's1'), (2, 's2')]) {
    test('the estimates of $id', () {
      final male = of(season: id, option: 'male');
      final female = of(season: id, option: 'female');
      final season = of(season: id);
      expect(
        (male.overlayBytes, female.overlayBytes),
        (overlayBytes[n]!.male, overlayBytes[n]!.female),
      );
      expect(
        (male.balancedBytes, female.balancedBytes),
        (balancedBytes[n]!.male, balancedBytes[n]!.female),
      );
      expect(
        (male.balanceBytes, female.balanceBytes),
        (balanceBytes[n]!.male, balanceBytes[n]!.female),
      );
      expect(
        (male.overlayMinutes, female.overlayMinutes),
        (overlayMinutes[n]!.male, overlayMinutes[n]!.female),
      );
      expect(
        (male.balanceMinutes, female.balanceMinutes),
        (balanceMinutes[n]!.male, balanceMinutes[n]!.female),
      );
      expect(
        (season.firstMinutes, season.stagingBytes, season.buildBytes),
        (firstMinutes[n], stagingBytes[n], buildBytes[n]),
      );
      expect(d.episodesOf(id), hasLength(episodeCountOf(n)));
    });
  }

  test('the conversion\'s spare bytes', () {
    expect(of().spareBytes, spareBytes);
  });

  test('the season labels and the Jesse options', () {
    expect([for (final s in d.seasons) s.label], ['Season One', 'Season Two']);
    expect(
      [for (final o in d.optionsOf('jesse')) (o.option, o.label)],
      [('male', 'Male Jesse'), ('female', 'Female Jesse')],
    );
  });
}
