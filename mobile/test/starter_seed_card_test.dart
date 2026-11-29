import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/onboarding/wardrobe_seed/seed_progress.dart';
import 'package:mobile/modules/wardrobe/widgets/starter_seed_card.dart';

/// "Enable wardrobe mode" counts towards per-category targets (tops 5,
/// bottoms 4, shoes 3, outerwear 2 — the backend's REAL_WARDROBE_TARGETS),
/// not a blind item count.
void main() {
  test('extra pieces in one category count only up to its target', () {
    const p = SeedProgress({'tops': 10, 'bottoms': 1});
    expect(p.towardRealWardrobe, 6);
    expect(p.realWardrobeGoal, 14);
    expect(p.realWardrobeReady, isFalse);
  });

  test('ready only when every category meets its target', () {
    const almost = SeedProgress({
      'tops': 9,
      'bottoms': 9,
      'shoes': 9,
      'outerwear': 1,
      'dresses': 4,
    });
    expect(almost.realWardrobeReady, isFalse);

    const ready = SeedProgress({
      'tops': 5,
      'bottoms': 4,
      'shoes': 3,
      'outerwear': 2,
    });
    expect(ready.towardRealWardrobe, 14);
    expect(ready.realWardrobeReady, isTrue);
  });
}
