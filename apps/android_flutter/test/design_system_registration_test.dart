import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lan_audio_android/ui/audio_console_theme.dart';

/// Spec section 9 G1: pubspec.yaml must register the DM Sans / IBM Plex Mono
/// families, and AudioConsoleType constants must use exactly those names so
/// the family identifiers cannot drift between the asset bundle and the code.
void main() {
  test('pubspec.yaml declares fonts with DM Sans and IBM Plex Mono families', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('fonts:'),
        reason: 'pubspec.yaml must contain a fonts: section');
    expect(pubspec, contains('family: DM Sans'),
        reason: 'DM Sans family must be registered in pubspec.yaml');
    expect(pubspec, contains('family: IBM Plex Mono'),
        reason: 'IBM Plex Mono family must be registered in pubspec.yaml');
  });

  test('AudioConsoleType family constants match the registered pubspec names', () {
    expect(AudioConsoleType.sansFamily, 'DM Sans');
    expect(AudioConsoleType.monoFamily, 'IBM Plex Mono');
  });
}