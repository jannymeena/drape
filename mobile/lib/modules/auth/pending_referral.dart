/// Invite & Earn: the inviter's code from an invite link
/// (`https://zoura.style/join/<code>` → the `/join/:code` route), held until
/// the next signup sends it as `referral_code`. In memory only — a link
/// opened, then the app killed before signing up, is simply forgotten.
class PendingReferral {
  PendingReferral._();

  static String? _code;

  static void remember(String code) {
    final c = code.trim().toUpperCase();
    if (RegExp(r'^[A-Z0-9]{2,16}$').hasMatch(c)) _code = c;
  }

  /// The code for this signup (then forgotten).
  static String? take() {
    final c = _code;
    _code = null;
    return c;
  }
}
