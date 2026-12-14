import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Colours shared with the TartuNLP demo sites (neurokone.ee, neurotolge.ee,
/// livesubs.ee, ner.tartunlp.ai). Widgets read them through [NkTokens] or the
/// [ColorScheme], never as literals, so light and dark mode stay in step.
abstract final class NkColors {
  static const Color purple = Color(0xFF7268D8);
  static const Color yellow = Color(0xFFE0B12B);
  static const Color red = Color(0xFFEF6650);
  static const Color teal = Color(0xFF4DB6AC);

  /// Avatar of the phone's own engine (System voice).
  static const Color systemVoice = Color(0xFF8B8B94);

  /// Icons drawn on a voice's colour.
  static const Color onVoice = Color(0xFFFFFFFF);

  /// Text and icons on the purple fill (buttons).
  static const Color onFill = Color(0xFFFFFFFF);
}

/// Design tokens that have no exact slot in [ColorScheme].
@immutable
class NkTokens extends ThemeExtension<NkTokens> {
  /// Page background behind the cards.
  final Color ground;

  /// Cards, sheets, the app bar.
  final Color card;

  /// Body text.
  final Color ink;

  /// Secondary text and icons.
  final Color muted;

  /// Dividers and inactive tracks.
  final Color line;

  /// The demos' purple as a fill (buttons, slider); the chosen voice's
  /// colour on the main page (see [nkVoiceTheme]).
  final Color fill;

  /// Text and icons on [fill].
  final Color onFill;

  /// The purple as text or an icon on [card]: lifted in dark mode to stay
  /// readable.
  final Color accent;

  /// Character counter, as the web's "0 / 1500".
  final Color counter;

  /// Highlight behind the sentence being read.
  final Color highlight;

  final Color okBackground, okForeground;
  final Color warnBackground, warnForeground;
  final Color infoBackground, infoForeground;

  const NkTokens({
    required this.ground,
    required this.card,
    required this.ink,
    required this.muted,
    required this.line,
    required this.fill,
    this.onFill = NkColors.onFill,
    required this.accent,
    required this.counter,
    required this.highlight,
    required this.okBackground,
    required this.okForeground,
    required this.warnBackground,
    required this.warnForeground,
    required this.infoBackground,
    required this.infoForeground,
  });

  static const NkTokens light = NkTokens(
    ground: Color(0xFFF4F4F4),
    card: Color(0xFFFFFFFF),
    ink: Color(0xFF282828),
    muted: Color(0xFF68686F),
    line: Color(0xFFE4E4EA),
    fill: NkColors.purple,
    accent: Color(0xFF5D52C8),
    counter: Color(0xFF666666),
    highlight: Color(0xFFE3E0FB),
    okBackground: Color(0xFFE2F3EA),
    okForeground: Color(0xFF1F6E4B),
    warnBackground: Color(0xFFFBF1D4),
    warnForeground: Color(0xFF6D5000),
    infoBackground: Color(0xFFECEBF9),
    infoForeground: Color(0xFF5D52C8),
  );

  static const NkTokens dark = NkTokens(
    ground: Color(0xFF121214),
    card: Color(0xFF1F1F24),
    ink: Color(0xFFECECF0),
    muted: Color(0xFFA1A1AB),
    line: Color(0xFF303037),
    fill: NkColors.purple,
    accent: Color(0xFFAAA3F6),
    counter: Color(0xFFA1A1AB),
    highlight: Color(0xFF3A3566),
    okBackground: Color(0xFF183526),
    okForeground: Color(0xFF8FDCB4),
    warnBackground: Color(0xFF3A3014),
    warnForeground: Color(0xFFF0CD6A),
    infoBackground: Color(0xFF26243C),
    infoForeground: Color(0xFFAAA3F6),
  );

  static NkTokens of(BuildContext context) =>
      Theme.of(context).extension<NkTokens>()!;

  @override
  NkTokens copyWith({
    Color? fill,
    Color? onFill,
    Color? accent,
    Color? highlight,
  }) => NkTokens(
    ground: ground,
    card: card,
    ink: ink,
    muted: muted,
    line: line,
    fill: fill ?? this.fill,
    onFill: onFill ?? this.onFill,
    accent: accent ?? this.accent,
    counter: counter,
    highlight: highlight ?? this.highlight,
    okBackground: okBackground,
    okForeground: okForeground,
    warnBackground: warnBackground,
    warnForeground: warnForeground,
    infoBackground: infoBackground,
    infoForeground: infoForeground,
  );

  @override
  NkTokens lerp(NkTokens? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return NkTokens(
      ground: l(ground, other.ground),
      card: l(card, other.card),
      ink: l(ink, other.ink),
      muted: l(muted, other.muted),
      line: l(line, other.line),
      fill: l(fill, other.fill),
      onFill: l(onFill, other.onFill),
      accent: l(accent, other.accent),
      counter: l(counter, other.counter),
      highlight: l(highlight, other.highlight),
      okBackground: l(okBackground, other.okBackground),
      okForeground: l(okForeground, other.okForeground),
      warnBackground: l(warnBackground, other.warnBackground),
      warnForeground: l(warnForeground, other.warnForeground),
      infoBackground: l(infoBackground, other.infoBackground),
      infoForeground: l(infoForeground, other.infoForeground),
    );
  }
}

/// Card corners, as the demos' text area.
const double nkCardRadius = 10;

/// Pill buttons: the demos use 21 px corners on 42 px buttons.
const OutlinedBorder nkPill = StadiumBorder();

ThemeData nkTheme(Brightness brightness) {
  final bool dark = brightness == Brightness.dark;
  final NkTokens t = dark ? NkTokens.dark : NkTokens.light;

  final ColorScheme scheme = ColorScheme(
    brightness: brightness,
    primary: t.accent,
    onPrimary: dark ? const Color(0xFF1E1A4D) : Colors.white,
    primaryContainer: t.highlight,
    onPrimaryContainer: t.ink,
    secondary: t.accent,
    onSecondary: dark ? const Color(0xFF1E1A4D) : Colors.white,
    secondaryContainer: t.highlight,
    onSecondaryContainer: t.ink,
    tertiary: NkColors.teal,
    onTertiary: const Color(0xFF282828),
    error: dark ? const Color(0xFFF2B8B5) : const Color(0xFFB3261E),
    onError: dark ? const Color(0xFF601410) : Colors.white,
    surface: t.card,
    onSurface: t.ink,
    onSurfaceVariant: t.muted,
    surfaceContainerLowest: t.card,
    surfaceContainerLow: t.card,
    surfaceContainer: t.card,
    surfaceContainerHigh: t.card,
    surfaceContainerHighest: t.line,
    outline: t.muted,
    outlineVariant: t.line,
    shadow: Colors.black,
    scrim: Colors.black,
    inverseSurface: const Color(0xFF2F2F35),
    onInverseSurface: const Color(0xFFF2F2F5),
    inversePrimary: const Color(0xFFC4BEFF),
    surfaceTint: Colors.transparent,
  );

  final ThemeData base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'Roboto',
  );
  final TextTheme text = base.textTheme.apply(
    bodyColor: t.ink,
    displayColor: t.ink,
  );

  final RoundedRectangleBorder cardShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(nkCardRadius),
  );

  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: t.ground,
    canvasColor: t.card,
    dividerColor: t.line,
    extensions: <ThemeExtension<dynamic>>[t],
    appBarTheme: AppBarTheme(
      backgroundColor: t.card,
      foregroundColor: t.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: text.titleLarge,
    ),
    cardTheme: CardThemeData(
      color: t.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: cardShape,
    ),
    iconTheme: IconThemeData(color: t.muted),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: t.fill,
        foregroundColor: NkColors.onFill,
        disabledBackgroundColor: t.line,
        disabledForegroundColor: t.muted,
        minimumSize: const Size(64, 48),
        shape: nkPill,
        textStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontSize: 16,
          fontWeight: FontWeight.w500,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: t.accent,
        shape: nkPill,
        textStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontSize: 15,
          fontWeight: FontWeight.w500,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: t.accent,
        side: BorderSide(color: t.accent),
        shape: nkPill,
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: t.fill,
      foregroundColor: Colors.white,
      elevation: 2,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: t.fill,
      linearTrackColor: t.line,
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: t.fill,
      inactiveTrackColor: t.line,
      thumbColor: t.fill,
      overlayColor: t.fill.withValues(alpha: 0.12),
      disabledActiveTrackColor: t.muted.withValues(alpha: 0.5),
      disabledInactiveTrackColor: t.line,
      disabledThumbColor: t.muted,
      trackHeight: 4,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: t.card,
      hintStyle: TextStyle(color: t.muted),
      contentPadding: const EdgeInsets.all(14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(nkCardRadius),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(nkCardRadius),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(nkCardRadius),
        borderSide: BorderSide(color: t.fill, width: 2),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: scheme.inverseSurface,
      contentTextStyle: TextStyle(
        fontFamily: 'Roboto',
        fontSize: 14,
        color: scheme.onInverseSurface,
      ),
      actionTextColor: scheme.inversePrimary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: t.card,
      surfaceTintColor: Colors.transparent,
      shape: cardShape,
      textStyle: text.bodyLarge,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: t.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: t.card,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: t.line,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: t.fill,
      selectionColor: t.fill.withValues(alpha: 0.3),
      selectionHandleColor: t.fill,
    ),
  );
}

double _contrast(Color a, Color b) {
  final double la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// [color] darkened (on a light [background]) or lightened (on a dark one)
/// until it reaches [ratio] contrast against it.
Color _readableOn(Color color, Color background, double ratio) {
  final bool darken = background.computeLuminance() > 0.5;
  HSLColor hsl = HSLColor.fromColor(color);
  for (int i = 0; i < 40 && _contrast(hsl.toColor(), background) < ratio; i++) {
    hsl = hsl.withLightness(
      (hsl.lightness + (darken ? -0.02 : 0.02)).clamp(0.0, 1.0),
    );
  }
  return hsl.toColor();
}

/// The main page in the chosen voice's colour, as on neurokone.ee: the
/// button, slider, progress bar and focus take it in place of the purple.
/// Text and outlines get a darker (light mode) or lighter (dark mode) shade
/// that stays readable, and the button's text is white or ink, whichever
/// reads better on the colour. [voiceColor] null (System voice) keeps purple.
ThemeData nkVoiceTheme(ThemeData base, Color? voiceColor) {
  if (voiceColor == null) return base;
  final NkTokens t = base.extension<NkTokens>()!;
  final bool dark = base.brightness == Brightness.dark;
  const Color inkOnFill = Color(0xFF282828);
  final Color onFill =
      _contrast(voiceColor, NkColors.onFill) >= _contrast(voiceColor, inkOnFill)
          ? NkColors.onFill
          : inkOnFill;
  final Color accent = _readableOn(voiceColor, t.card, 4.5);
  final Color highlight = Color.alphaBlend(
    voiceColor.withValues(alpha: dark ? 0.30 : 0.22),
    t.card,
  );
  final NkTokens voice = t.copyWith(
    fill: voiceColor,
    onFill: onFill,
    accent: accent,
    highlight: highlight,
  );
  return base.copyWith(
    extensions: <ThemeExtension<dynamic>>[voice],
    colorScheme: base.colorScheme.copyWith(
      primary: accent,
      secondary: accent,
      primaryContainer: highlight,
      secondaryContainer: highlight,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: base.filledButtonTheme.style!.copyWith(
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.disabled) ? t.line : voiceColor,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled) ? t.muted : onFill,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: base.textButtonTheme.style!.copyWith(
        foregroundColor: WidgetStatePropertyAll(accent),
      ),
    ),
    sliderTheme: base.sliderTheme.copyWith(
      activeTrackColor: voiceColor,
      thumbColor: voiceColor,
      overlayColor: voiceColor.withValues(alpha: 0.12),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: voiceColor,
      linearTrackColor: t.line,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: accent,
      selectionColor: voiceColor.withValues(alpha: 0.3),
      selectionHandleColor: voiceColor,
    ),
  );
}
