import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_audio_android/main.dart' as app;
import 'package:lan_audio_android/ui/tokens/lan_themes.dart';
import 'package:lan_audio_android/ui/widgets/lan_theme_picker.dart';

void main() {
  test('existing persisted values migrate without changing the IPC format', () {
    expect(app.ThemeStore.decode('"dark"'), app.AppThemeMode.console);
    expect(app.ThemeStore.decode('"light"'), app.AppThemeMode.island);
    expect(app.ThemeStore.decode('"system"'), app.AppThemeMode.island);
    expect(app.ThemeStore.decode(''), app.AppThemeMode.island);
    expect(app.ThemeStore.decode('garbage'), app.AppThemeMode.island);
    expect(LanThemeId.fromWire('dark'), LanThemeId.console);
    for (final mode in [
      app.AppThemeMode.island,
      app.AppThemeMode.console,
      app.AppThemeMode.consoleLight,
    ]) {
      expect(app.ThemeStore.decode(app.ThemeStore.encode(mode)), mode);
    }
  });

  testWidgets('getThemeMode completes before installing the first app theme', (
    tester,
  ) async {
    const chan = MethodChannel('lan_audio/platform');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(chan, (call) async {
      if (call.method == 'getThemeMode') return '"dark"';
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(chan, null));
    await app.main();
    await tester.pump();
    final theme = tester.widget<MaterialApp>(find.byType(MaterialApp)).theme!;
    expect(theme.extension<LanTokens>(), same(LanTokens.console));
    expect(theme.brightness, Brightness.dark);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('theme tokens and selector update, even at 360dp', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var id = LanThemeId.island;
    var consoleBrightness = Brightness.dark;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, update) {
          return MaterialApp(
            theme: buildLanTheme(id, consoleBrightness: consoleBrightness),
            themeAnimationDuration: Duration.zero,
            home: Builder(
              builder: (context) {
                expect(context.lanShape.mascot, id == LanThemeId.island);
                expect(context.lan.text, switch (id) {
                  LanThemeId.island => LanTokens.island.text,
                  LanThemeId.console =>
                    consoleBrightness == Brightness.dark
                        ? LanTokens.console.text
                        : LanTokens.light.text,
                });
                return Scaffold(
                  body: Padding(
                    padding: const EdgeInsets.all(16),
                    child: LanThemePicker(
                      isZh: false,
                      selected: id,
                      consoleBrightness: consoleBrightness,
                      onSelected: (value) => update(() => id = value),
                      onConsoleBrightnessChanged: (value) =>
                          update(() => consoleBrightness = value),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
    expect(find.byKey(const Key('settings_console_light')), findsNothing);
    await tester.tap(find.byKey(const Key('settings_theme_console')));
    await tester.pumpAndSettle();
    expect(id, LanThemeId.console);
    await tester.tap(find.byKey(const Key('settings_console_light')));
    await tester.pumpAndSettle();
    expect(consoleBrightness, Brightness.light);
    expect(tester.takeException(), isNull);
  });
}
