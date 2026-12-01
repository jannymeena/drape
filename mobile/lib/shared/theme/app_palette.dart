import 'package:flutter/material.dart';

/// The app's colours, light and dark, as a [ThemeExtension] — read them with
/// `context.colors.<name>` so every widget follows the theme (Profile →
/// Theme: System / Light / Dark).
///
/// The names are the design's roles from the light mock-ups (ivory page,
/// espresso brand, ink text, sage/gold accents…); the dark set keeps each
/// role and gives it the "warm espresso" night look from the handoff
/// (`appearance_settings`: "Warm espresso background · Easy on eyes at
/// night"; Stitch dark surfaces #1A120B / #2A1810, cream text #FDF9F4 /
/// #F5E8D8).
///
/// Two names cover a fill *and* what sits on it:
///   * [white] is a card / sheet surface (white in light, a raised espresso
///     in dark);
///   * [onAccent] is text or an icon on a filled accent (an espresso button,
///     a sage toast) or over a photo — white in both themes. The dark
///     accents stay mid-tone so white still reads on them, and they still
///     read as text on the dark page.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.brightness,
    required this.espresso,
    required this.espressoDark,
    required this.espressoDeep,
    required this.brandText,
    required this.ivory,
    required this.ivoryDim,
    required this.ivoryWarm,
    required this.ivoryHigh,
    required this.sand,
    required this.tan,
    required this.tanFixed,
    required this.ink,
    required this.inkSoft,
    required this.taupe,
    required this.taupeSoft,
    required this.taglineGrey,
    required this.sage,
    required this.sageDim,
    required this.sageContent,
    required this.goldDark,
    required this.gold,
    required this.goldSoft,
    required this.mist,
    required this.mistInk,
    required this.error,
    required this.errorContainer,
    required this.onErrorContainer,
    required this.white,
    required this.black,
    required this.onAccent,
    required this.cream,
    required this.goldDeep,
    required this.fillStrong,
    required this.inkDeep,
    required this.ctaTop,
    required this.toast,
  });

  final Brightness brightness;

  // ─── Brand ──────────────────────────────────────────────────────
  final Color espresso;
  final Color espressoDark;
  final Color espressoDeep;
  final Color brandText;

  // ─── Neutrals (page and surfaces) ───────────────────────────────
  final Color ivory;
  final Color ivoryDim;
  final Color ivoryWarm;

  /// Selected-option fill and the step pill (Stitch `surface-container-high`).
  final Color ivoryHigh;
  final Color sand;
  final Color tan;
  final Color tanFixed;

  // ─── Text ───────────────────────────────────────────────────────
  final Color ink;
  final Color inkSoft;
  final Color taupe;
  final Color taupeSoft;
  final Color taglineGrey;

  // ─── Accent: sage (secondary) ───────────────────────────────────
  final Color sage;
  final Color sageDim;
  final Color sageContent;

  // ─── Accent: gold (tertiary) ────────────────────────────────────
  final Color goldDark;
  final Color gold;
  final Color goldSoft;

  // ─── Accent: mist (weather on Today) ────────────────────────────
  final Color mist;
  final Color mistInk;

  // ─── Status ─────────────────────────────────────────────────────
  final Color error;
  final Color errorContainer;
  final Color onErrorContainer;

  // ─── Surfaces and on-accent ─────────────────────────────────────
  /// A card / sheet surface (see the class doc).
  final Color white;
  final Color black;

  /// Text or an icon on a filled accent (see the class doc).
  final Color onAccent;

  /// The warm cream of the nudge cards on Today and Wardrobe.
  final Color cream;

  /// The nudge cards' gold (bars, counters, ring).
  final Color goldDeep;

  /// A strong filled control under white text (dark CTA buttons, selected
  /// chips, badges): deep espresso in light, a mid espresso in dark — not
  /// [espressoDark], which is a heading tone (light) in dark.
  final Color fillStrong;

  /// The darkest text (headings on sheets): [espressoDeep]'s text role —
  /// that one stays near-black in dark for scrims.
  final Color inkDeep;

  /// The light end of the espresso CTA gradients (… → [espresso]).
  final Color ctaTop;

  /// Toasts and snackbars under white text: near-black in light, a raised
  /// espresso in dark (near-black would vanish into the dark page).
  final Color toast;

  bool get isDark => brightness == Brightness.dark;

  static const light = AppPalette(
    brightness: Brightness.light,
    espresso: Color(0xFF6B4530),
    espressoDark: Color(0xFF512F1B),
    espressoDeep: Color(0xFF18100A),
    brandText: Color(0xFFF5EDE4),
    ivory: Color(0xFFFDF9F4),
    ivoryDim: Color(0xFFF7F3EE),
    ivoryWarm: Color(0xFFF1EDE8),
    ivoryHigh: Color(0xFFEBE8E3),
    sand: Color(0xFFE6E2DD),
    tan: Color(0xFFE9B499),
    tanFixed: Color(0xFFFFDBCA),
    ink: Color(0xFF1C1C19),
    inkSoft: Color(0xFF51443E),
    taupe: Color(0xFF83746D),
    taupeSoft: Color(0xFFD5C3BB),
    taglineGrey: Color(0xFF9C8878),
    sage: Color(0xFF53643A),
    sageDim: Color(0xFFD5EAB4),
    sageContent: Color(0xFF596A3F),
    goldDark: Color(0xFF4C3300),
    gold: Color(0xFFE4BA77),
    goldSoft: Color(0xFFEBC07D),
    mist: Color(0xFFEAF0F4),
    mistInk: Color(0xFF3E5566),
    error: Color(0xFFBA1A1A),
    errorContainer: Color(0xFFFFDAD6),
    onErrorContainer: Color(0xFF93000A),
    white: Color(0xFFFFFFFF),
    black: Color(0xFF000000),
    onAccent: Color(0xFFFFFFFF),
    cream: Color(0xFFFFF8EC),
    goldDeep: Color(0xFFC8901C),
    fillStrong: Color(0xFF512F1B),
    inkDeep: Color(0xFF18100A),
    ctaTop: Color(0xFF7B5238),
    toast: Color(0xFF18100A),
  );

  static const dark = AppPalette(
    brightness: Brightness.dark,
    espresso: Color(0xFFA87656),
    espressoDark: Color(0xFFE8CDB5),
    espressoDeep: Color(0xFF0B0704),
    brandText: Color(0xFFF5EDE4),
    ivory: Color(0xFF17100A),
    ivoryDim: Color(0xFF1F160F),
    ivoryWarm: Color(0xFF2A1F17),
    ivoryHigh: Color(0xFF34271D),
    sand: Color(0xFF3B2D23),
    tan: Color(0xFF9C6A4E),
    tanFixed: Color(0xFF4A3020),
    ink: Color(0xFFF3EBE3),
    inkSoft: Color(0xFFCBBDB2),
    taupe: Color(0xFFB5A69B),
    taupeSoft: Color(0xFF4D3D33),
    taglineGrey: Color(0xFF9C8878),
    sage: Color(0xFF7F9663),
    sageDim: Color(0xFF33402A),
    sageContent: Color(0xFFBDD0A0),
    goldDark: Color(0xFFEACB92),
    gold: Color(0xFFC99A55),
    goldSoft: Color(0xFF6B5228),
    mist: Color(0xFF22303A),
    mistInk: Color(0xFFA9C1D2),
    error: Color(0xFFFFB4AB),
    errorContainer: Color(0xFF5C1A16),
    onErrorContainer: Color(0xFFFFDAD6),
    white: Color(0xFF231910),
    black: Color(0xFF000000),
    onAccent: Color(0xFFFFFFFF),
    cream: Color(0xFF261B12),
    goldDeep: Color(0xFFD9A441),
    fillStrong: Color(0xFF8E5F43),
    inkDeep: Color(0xFFF3EBE3),
    ctaTop: Color(0xFFB98463),
    toast: Color(0xFF3B2D23),
  );

  @override
  AppPalette copyWith() => this;

  @override
  AppPalette lerp(AppPalette? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppPalette(
      brightness: t < 0.5 ? brightness : other.brightness,
      espresso: l(espresso, other.espresso),
      espressoDark: l(espressoDark, other.espressoDark),
      espressoDeep: l(espressoDeep, other.espressoDeep),
      brandText: l(brandText, other.brandText),
      ivory: l(ivory, other.ivory),
      ivoryDim: l(ivoryDim, other.ivoryDim),
      ivoryWarm: l(ivoryWarm, other.ivoryWarm),
      ivoryHigh: l(ivoryHigh, other.ivoryHigh),
      sand: l(sand, other.sand),
      tan: l(tan, other.tan),
      tanFixed: l(tanFixed, other.tanFixed),
      ink: l(ink, other.ink),
      inkSoft: l(inkSoft, other.inkSoft),
      taupe: l(taupe, other.taupe),
      taupeSoft: l(taupeSoft, other.taupeSoft),
      taglineGrey: l(taglineGrey, other.taglineGrey),
      sage: l(sage, other.sage),
      sageDim: l(sageDim, other.sageDim),
      sageContent: l(sageContent, other.sageContent),
      goldDark: l(goldDark, other.goldDark),
      gold: l(gold, other.gold),
      goldSoft: l(goldSoft, other.goldSoft),
      mist: l(mist, other.mist),
      mistInk: l(mistInk, other.mistInk),
      error: l(error, other.error),
      errorContainer: l(errorContainer, other.errorContainer),
      onErrorContainer: l(onErrorContainer, other.onErrorContainer),
      white: l(white, other.white),
      black: l(black, other.black),
      onAccent: l(onAccent, other.onAccent),
      cream: l(cream, other.cream),
      goldDeep: l(goldDeep, other.goldDeep),
      fillStrong: l(fillStrong, other.fillStrong),
      inkDeep: l(inkDeep, other.inkDeep),
      ctaTop: l(ctaTop, other.ctaTop),
      toast: l(toast, other.toast),
    );
  }
}

/// `context.colors.ivory` — the current theme's [AppPalette].
extension AppPaletteContext on BuildContext {
  AppPalette get colors =>
      Theme.of(this).extension<AppPalette>() ?? AppPalette.light;
}
