import 'package:flutter/material.dart';

import 'lan_tokens.dart';
export 'lan_tokens.dart';

enum LanThemeId {
  island,
  console;

  static LanThemeId fromWire(String? value) => switch (value?.trim()) {
    'dark' || 'console' || 'console-light' || 'console-dark' || 'console-system' => console,
    _ => island,
  };

  String toWire() => name;
}

enum ModeStyle { bubbles, track }

@immutable
class LanShape extends ThemeExtension<LanShape> {
  const LanShape({
    required this.cardRadius,
    required this.buttonRadius,
    required this.cardBorder,
    required this.buttonBorder,
    required this.buttonHeight,
    required this.ledge,
    required this.displayFamily,
    required this.bodyFamily,
    required this.mascot,
    required this.modeStyle,
  });

  final double cardRadius, buttonRadius, cardBorder, buttonBorder;
  final double buttonHeight, ledge;
  final String displayFamily, bodyFamily;
  final bool mascot;
  final ModeStyle modeStyle;

  // Reuse the existing licensed asset; Android selects its CJK system fallback.
  static const island = LanShape(
    cardRadius: 28,
    buttonRadius: 28,
    cardBorder: 3,
    buttonBorder: 3,
    buttonHeight: 56,
    ledge: 4,
    displayFamily: 'DM Sans',
    bodyFamily: 'DM Sans',
    mascot: true,
    modeStyle: ModeStyle.bubbles,
  );
  static const console = LanShape(
    cardRadius: 14,
    buttonRadius: 10,
    cardBorder: 1,
    buttonBorder: 0,
    buttonHeight: 48,
    ledge: 0,
    displayFamily: 'DM Sans',
    bodyFamily: 'DM Sans',
    mascot: false,
    modeStyle: ModeStyle.track,
  );

  @override
  LanShape copyWith() => this;
  @override
  LanShape lerp(ThemeExtension<LanShape>? other, double t) =>
      t < .5 || other is! LanShape ? this : other;
}

extension LanShapeContext on BuildContext {
  LanShape get lanShape =>
      Theme.of(this).extension<LanShape>() ?? LanShape.console;
  TextStyle get lanDisplay =>
      TextStyle(fontFamily: lanShape.displayFamily, color: lan.text);
}

ThemeData buildLanTheme(
  LanThemeId id, {
  Brightness consoleBrightness = Brightness.dark,
}) {
  final island = id == LanThemeId.island;
  final brightness = island ? Brightness.light : consoleBrightness;
  final t = island
      ? LanTokens.island
      : brightness == Brightness.dark
      ? LanTokens.console
      : LanTokens.light;
  final s = island ? LanShape.island : LanShape.console;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: t.primary,
        brightness: brightness,
      ).copyWith(
        primary: t.primary,
        onPrimary: t.onPrimary,
        secondary: t.accent,
        onSecondary: brightness == Brightness.dark ? t.bg : Colors.white,
        surface: t.surface,
        surfaceContainer: t.surface2,
        onSurface: t.text,
        onSurfaceVariant: t.text2,
        outline: t.borderStrong,
        error: t.error,
      );
  return ThemeData(
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: t.bg,
    cardColor: t.surface,
    useMaterial3: true,
    fontFamily: s.bodyFamily,
    appBarTheme: AppBarTheme(
      backgroundColor: t.bg,
      foregroundColor: t.text,
      elevation: 0,
      centerTitle: false,
    ),
    dividerColor: t.border,
    extensions: [t, s],
  );
}
