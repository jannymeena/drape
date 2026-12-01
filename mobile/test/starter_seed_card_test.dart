import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/onboarding/wardrobe_seed/seed_progress.dart';

/// "Enable wardrobe mode" counts toward the user's own rows (every user's
/// `seedTargets`, plus `seedWomenswearRows` for womenswear — the backend's
/// `real_wardrobe_targets`), not a blind item count, and the goal is never a
/// fixed number.
void main() {
  test('extra pieces in one row count only up to its suggestion', () {
    const p = SeedProgress({'tops': 10, 'bottoms': 1});
    expect(p.toward, 6);
    expect(p.goal, seedGoalFor(dresses: false));
    expect(p.complete, isFalse);
  });

  test('the goal is the user\'s rows summed', () {
    int sum(List<SeedTarget> rows) => rows.fold(0, (s, t) => s + t.target);
    expect(seedGoalFor(dresses: false), sum(seedTargets));
    expect(
      seedGoalFor(dresses: true),
      sum(seedTargets) + sum(seedWomenswearRows),
    );
    expect(const SeedProgress({}, dresses: true).rows.last.category, 'dresses');
  });

  test(
    'complete (the switch) only when every one of the user\'s rows is met',
    () {
      const separates = {'tops': 5, 'bottoms': 4, 'shoes': 3, 'outerwear': 2};
      expect(const SeedProgress(separates).complete, isTrue);
      // Womenswear waits on the dresses row too.
      expect(const SeedProgress(separates, dresses: true).complete, isFalse);
      expect(
        const SeedProgress({
          ...separates,
          'dresses': 2,
        }, dresses: true).complete,
        isTrue,
      );
      // Lots of everything else doesn't make up for a short row.
      const almost = SeedProgress({
        'tops': 9,
        'bottoms': 9,
        'shoes': 9,
        'outerwear': 1,
        'dresses': 4,
      }, dresses: true);
      expect(almost.complete, isFalse);
    },
  );
}
