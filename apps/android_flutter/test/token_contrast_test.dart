import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_audio_android/ui/audio_console_theme.dart';
import 'package:lan_audio_android/ui/tokens/lan_tokens.dart';

/// Relative luminance per WCAG 2.x: linearize each sRGB channel, then
/// combine with the standard coefficients.
double _linearize(int channel) {
  final double c = channel / 255.0;
  return c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
}

double _relativeLuminance(Color color) {
  final double r = _linearize((color.r * 255.0).round() & 0xFF);
  final double g = _linearize((color.g * 255.0).round() & 0xFF);
  final double b = _linearize((color.b * 255.0).round() & 0xFF);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

double _contrastRatio(Color a, Color b) {
  final double la = _relativeLuminance(a);
  final double lb = _relativeLuminance(b);
  final double lighter = la > lb ? la : lb;
  final double darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

/// Spec section 9 G4: WCAG contrast floors for the AudioConsole palettes.
void main() {
  for (final (name, palette) in [
    ('island', LanTokens.island),
    ('console dark', LanTokens.console),
    ('console light', LanTokens.light),
  ]) {
    test('$name shared text and action tokens meet 4.5:1', () {
      final pairs = [
        (palette.text, palette.bg), (palette.text, palette.surface),
        (palette.text2, palette.surface), (palette.text3, palette.surface2),
        (palette.onPrimary, palette.primary), (palette.accent, palette.surface),
        (palette.errorText, palette.surface), (palette.info, palette.surface),
        (palette.amber, palette.surface),
        for (final fill in palette.soft) (palette.onSoft, fill),
      ];
      for (final (foreground, background) in pairs) {
        expect(_contrastRatio(foreground, background), greaterThanOrEqualTo(4.5),
            reason: '$name: $foreground on $background');
      }
    });
  }

  group('dark palette (AudioConsoleColors)', () {
    test('text on bg meets 4.5:1', () {
      expect(_contrastRatio(AudioConsoleColors.text, AudioConsoleColors.bg),
          greaterThanOrEqualTo(4.5));
    });

    test('text on surface meets 4.5:1', () {
      expect(_contrastRatio(AudioConsoleColors.text, AudioConsoleColors.surface),
          greaterThanOrEqualTo(4.5));
    });

    test('text2 on bg meets 4.5:1', () {
      expect(_contrastRatio(AudioConsoleColors.text2, AudioConsoleColors.bg),
          greaterThanOrEqualTo(4.5));
    });

    test('text2 on surface meets 4.5:1', () {
      expect(_contrastRatio(AudioConsoleColors.text2, AudioConsoleColors.surface),
          greaterThanOrEqualTo(4.5));
    });

    test('teal on surface meets 3:1 (large text / UI component)', () {
      expect(_contrastRatio(AudioConsoleColors.teal, AudioConsoleColors.surface),
          greaterThanOrEqualTo(3.0));
    });

    test('bg as foreground over teal meets 3:1 (on-teal label)', () {
      expect(_contrastRatio(AudioConsoleColors.bg, AudioConsoleColors.teal),
          greaterThanOrEqualTo(3.0));
    });

    test('errorText on surface meets 4.5:1', () {
      expect(_contrastRatio(AudioConsoleColors.errorText, AudioConsoleColors.surface),
          greaterThanOrEqualTo(4.5));
    });

    test('text3 on surface meets 3:1 (graphics-only rule)', () {
      expect(_contrastRatio(AudioConsoleColors.text3, AudioConsoleColors.surface),
          greaterThanOrEqualTo(3.0));
    });
  });

  group('light palette (AudioConsoleLightColors)', () {
    test('text on bg meets 4.5:1', () {
      expect(_contrastRatio(AudioConsoleLightColors.text, AudioConsoleLightColors.bg),
          greaterThanOrEqualTo(4.5));
    });

    test('text2 on surface meets 4.5:1', () {
      expect(_contrastRatio(AudioConsoleLightColors.text2, AudioConsoleLightColors.surface),
          greaterThanOrEqualTo(4.5));
    });

    test('teal on surface meets 3:1 (large text / UI component)', () {
      expect(_contrastRatio(AudioConsoleLightColors.teal, AudioConsoleLightColors.surface),
          greaterThanOrEqualTo(3.0));
    });
  });
}