import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/auth/pending_referral.dart';

void main() {
  test('an invite code is kept for one signup, upper-cased', () {
    PendingReferral.remember(' kugan7 ');
    expect(PendingReferral.take(), 'KUGAN7');
    expect(PendingReferral.take(), isNull);
  });

  test('junk from a link is ignored', () {
    PendingReferral.remember('../../etc');
    expect(PendingReferral.take(), isNull);
  });
}
