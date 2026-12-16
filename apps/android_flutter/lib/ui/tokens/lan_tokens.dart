import 'package:flutter/material.dart';

/// Semantic colors shared by Island and both Console variants.
@immutable
class LanTokens extends ThemeExtension<LanTokens> {
  const LanTokens({
    required this.bg,
    required this.bg2,
    required this.surface,
    required this.surface2,
    required this.border,
    required this.borderStrong,
    required this.text,
    required this.text2,
    required this.text3,
    required this.primary,
    required this.onPrimary,
    required this.accent,
    required this.accentDim,
    required this.glow,
    required this.amber,
    required this.error,
    required this.errorText,
    required this.info,
    required this.soft,
    required this.onSoft,
    required this.ledgeCard,
    required this.ledgeButton,
  });

  final Color bg;
  final Color bg2;
  final Color surface;
  final Color surface2;
  final Color border;
  final Color borderStrong;
  final Color text;
  final Color text2;
  final Color text3;
  final Color primary;
  final Color onPrimary;
  final Color accent;
  final Color accentDim;
  final Color glow;
  final Color amber;
  final Color error;
  final Color errorText;
  final Color info;
  final List<Color> soft;
  final Color onSoft;
  final Color ledgeCard;
  final Color ledgeButton;

  Color get bg3 => surface2;
  Color get navBackground => bg;
  Color get navActive => accent;
  Color get navInactive => text2;
  Color get teal => accent;
  Color get tealDim => accentDim;
  Color get tealGlow => glow;
  Color get onTeal => onPrimary;

  static const island = LanTokens(
    bg: Color(0xFFFBF3DC),
    bg2: Color(0xFFF4EACB),
    surface: Color(0xFFFFFDF4),
    surface2: Color(0xFFF5ECCD),
    border: Color(0xFFEADFB9),
    borderStrong: Color(0xFF5B4A36),
    text: Color(0xFF5B4A36),
    text2: Color(0xFF74644E),
    text3: Color(0xFF78674F),
    primary: Color(0xFF8FD18A),
    onPrimary: Color(0xFF3B2F20),
    accent: Color(0xFF266E48),
    accentDim: Color(0x1F266E48),
    glow: Color(0x738FD18A),
    amber: Color(0xFFB45309),
    error: Color(0xFFB42318),
    errorText: Color(0xFFB42318),
    info: Color(0xFF2F6FB0),
    soft: [
      Color(0xFFFFC4D0),
      Color(0xFFBFE8F5),
      Color(0xFFFFE49A),
      Color(0xFFCDEBB5),
    ],
    onSoft: Color(0xFF3B2F20),
    ledgeCard: Color(0xFFCDBB84),
    ledgeButton: Color(0xFF5B4A36),
  );

  static const console = LanTokens(
    bg: Color(0xFF0C0F14),
    bg2: Color(0xFF131720),
    surface: Color(0xFF1E2433),
    surface2: Color(0xFF252B3B),
    border: Color(0x12FFFFFF),
    borderStrong: Color(0x1FFFFFFF),
    text: Color(0xFFF0F2F7),
    text2: Color(0xFFA0ABBE),
    text3: Color(0xFFA0ABBE),
    primary: Color(0xFF00D4AA),
    onPrimary: Color(0xFF0C0F14),
    accent: Color(0xFF00D4AA),
    accentDim: Color(0x1F00D4AA),
    glow: Color(0x4000D4AA),
    amber: Color(0xFFF59E0B),
    error: Color(0xFFEF4444),
    errorText: Color(0xFFF87171),
    info: Color(0xFF60A5FA),
    soft: [
      Color(0xFF252B3B),
      Color(0xFF252B3B),
      Color(0xFF252B3B),
      Color(0xFF252B3B),
    ],
    onSoft: Color(0xFFF0F2F7),
    ledgeCard: Color(0x00000000),
    ledgeButton: Color(0x00000000),
  );

  static const light = LanTokens(
    bg: Color(0xFFF5F7FA),
    bg2: Color(0xFFEEF1F5),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFEEF1F5),
    border: Color(0x1A0F141B),
    borderStrong: Color(0x2E0F141B),
    text: Color(0xFF0F141B),
    text2: Color(0xFF4A5568),
    text3: Color(0xFF505B6E),
    primary: Color(0xFF00806A),
    onPrimary: Color(0xFFFFFFFF),
    accent: Color(0xFF006E5B),
    accentDim: Color(0x1F00806A),
    glow: Color(0x4000806A),
    amber: Color(0xFF9E4306),
    error: Color(0xFFB91C1C),
    errorText: Color(0xFFB91C1C),
    info: Color(0xFF1F53BE),
    soft: [
      Color(0xFFEEF1F5),
      Color(0xFFEEF1F5),
      Color(0xFFEEF1F5),
      Color(0xFFEEF1F5),
    ],
    onSoft: Color(0xFF0F141B),
    ledgeCard: Color(0x00000000),
    ledgeButton: Color(0x00000000),
  );

  static const dark = console;

  @override
  LanTokens copyWith() => this;
  @override
  LanTokens lerp(ThemeExtension<LanTokens>? other, double t) =>
      t < .5 || other is! LanTokens ? this : other;
}

extension LanTokensContext on BuildContext {
  LanTokens get lan =>
      Theme.of(this).extension<LanTokens>() ??
      (Theme.of(this).brightness == Brightness.dark
          ? LanTokens.console
          : LanTokens.light);
}
