import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_audio_android/main.dart' show AppThemeMode, ThemeStore;
import 'package:lan_audio_android/services/mic_capture_service.dart';
import 'package:lan_audio_android/ui/audio_console_theme.dart';
import 'package:lan_audio_android/ui/pages/settings_page.dart';
import 'package:lan_audio_android/widgets/capsule_button.dart';

void main() {
  group('light palette', () {
    test('light theme exposes contrast-checked §4.6 values', () {
      expect(AudioConsoleLightColors.bg, const Color(0xFFF5F7FA));
      expect(AudioConsoleLightColors.bg2, const Color(0xFFEEF1F5));
      expect(AudioConsoleLightColors.surface, const Color(0xFFFFFFFF));
      expect(AudioConsoleLightColors.teal, const Color(0xFF00806A));
      expect(AudioConsoleLightColors.amber, const Color(0xFFB45309));
      expect(AudioConsoleLightColors.error, const Color(0xFFB91C1C));
      expect(AudioConsoleLightColors.errorText, const Color(0xFFB91C1C));
      expect(AudioConsoleLightColors.text, const Color(0xFF0F141B));
      expect(AudioConsoleLightColors.text2, const Color(0xFF4A5568));
      expect(AudioConsoleLightColors.text3, const Color(0xFF6B7789));
    });

    test('buildAudioConsoleLightTheme uses ColorScheme.light', () {
      final theme = buildAudioConsoleLightTheme();
      expect(theme.brightness, Brightness.light);
      expect(theme.colorScheme.brightness, Brightness.light);
      expect(theme.scaffoldBackgroundColor, const Color(0xFFF5F7FA));
      expect(theme.cardColor, const Color(0xFFFFFFFF));
      expect(theme.colorScheme.primary, const Color(0xFF00806A));
      expect(theme.colorScheme.secondary, const Color(0xFFB45309));
      expect(theme.colorScheme.error, const Color(0xFFB91C1C));
      expect(theme.useMaterial3, isTrue);
    });

    test('dark theme values are unchanged', () {
      final dark = buildAudioConsoleTheme();
      expect(dark.brightness, Brightness.dark);
      expect(dark.scaffoldBackgroundColor, const Color(0xFF0C0F14));
      expect(AudioConsoleColors.teal, const Color(0xFF00D4AA));
      expect(AudioConsoleColors.amber, const Color(0xFFF59E0B));
      expect(AudioConsoleColors.error, const Color(0xFFEF4444));
      expect(AudioConsoleColors.errorText, const Color(0xFFF87171));
      expect(AudioConsoleColors.text, const Color(0xFFF0F2F7));
      expect(AudioConsoleColors.text2, const Color(0xFF8892A4));
      expect(AudioConsoleColors.surface, const Color(0xFF1E2433));
    });

    test('ThemeStore round-trips all modes and defaults safely', () {
      for (final mode in AppThemeMode.values) {
        expect(ThemeStore.decode(ThemeStore.encode(mode)), mode);
      }
      expect(ThemeStore.decode(''), AppThemeMode.system);
      expect(ThemeStore.decode('garbage'), AppThemeMode.system);
      expect(ThemeStore.decode('"light"'), AppThemeMode.light);
    });
  });

  group('theme selector', () {
    Widget page(List<AppThemeMode> changes, AppThemeMode mode) => MaterialApp(
          theme: buildAudioConsoleLightTheme(),
          home: SettingsPage(
            isZh: false,
            preferredCodec: null,
            onPreferredCodecChanged: (_) {},
            eqEnabled: false,
            eqLowDb: 0,
            eqMidDb: 0,
            eqHighDb: 0,
            onSetEq:
                ({bool? enabled, int? lowDb, int? midDb, int? highDb}) {},
            onApplyEqPreset: (_) {},
            micService: MicCaptureService(),
            micEnabled: false,
            serviceTargetHost: null,
            reverseChannelPort: 7878,
            onToggleMic: () async {},
            loudnessNormalizationEnabled: false,
            onSetLoudnessNormalization: (_) {},
            masterGainDb: 0.0,
            onMasterGainChanged: (_) {},
            lang: 'en',
            onLangChanged: (_) {},
            themeMode: mode,
            onThemeModeChanged: changes.add,
            onOpenPowerSavingGuide: () {},
            onCheckUpdate: () {},
            updateCheckRunning: false,
            autoConnectEnabled: false,
            onAutoConnectChanged: (_) {},
            debugData: const <String, String>{},
          ),
        );

    testWidgets('Light/Dark/Auto capsules are present and wired', (tester) async {
      final changes = <AppThemeMode>[];
      await tester.binding.setSurfaceSize(const Size(480, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(page(changes, AppThemeMode.system));
      await tester.pump();

      final light = find.byKey(const Key('settings_theme_light'));
      final dark = find.byKey(const Key('settings_theme_dark'));
      final auto = find.byKey(const Key('settings_theme_auto'));
      expect(light, findsOneWidget);
      expect(dark, findsOneWidget);
      expect(auto, findsOneWidget);
      // 'Auto' also labels the codec auto capsule; assert inside our keys.
      expect(
        tester.widget<CapsuleButton>(light).label,
        'Light',
      );
      expect(tester.widget<CapsuleButton>(dark).label, 'Dark');
      expect(tester.widget<CapsuleButton>(auto).label, 'Auto');

      CapsuleButton btn(Finder f) => tester.widget<CapsuleButton>(f);
      expect(btn(auto).selected, isTrue);
      expect(btn(light).selected, isFalse);
      expect(btn(dark).selected, isFalse);

      await tester.ensureVisible(light);
      await tester.pump();
      await tester.tap(light);
      await tester.pump();
      await tester.ensureVisible(dark);
      await tester.pump();
      await tester.tap(dark);
      await tester.pump();
      await tester.ensureVisible(auto);
      await tester.pump();
      await tester.tap(auto);
      await tester.pump();
      expect(changes, [
        AppThemeMode.light,
        AppThemeMode.dark,
        AppThemeMode.system,
      ]);
    });

    testWidgets('selected capsule reflects current themeMode', (tester) async {
      await tester.binding.setSurfaceSize(const Size(480, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(page(<AppThemeMode>[], AppThemeMode.light));
      await tester.pump();
      final light = find.byKey(const Key('settings_theme_light'));
      CapsuleButton btn(Finder f) => tester.widget<CapsuleButton>(f);
      expect(btn(light).selected, isTrue);
    });
  });
}
