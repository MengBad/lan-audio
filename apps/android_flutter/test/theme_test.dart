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
      app.AppThemeMode.consoleSystem,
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
    final theme = Theme.of(tester.element(find.byType(app.MainShell)));
    expect(theme.extension<LanTokens>(), same(LanTokens.console));
    expect(theme.brightness, Brightness.dark);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('remembers console preference even when Island is selected', () {
    final raw = app.ThemeStore.encode(
      app.AppThemeMode.island,
      console: app.AppThemeMode.consoleLight,
    );
    final restored = app.ThemeStore.preference(raw);
    expect(restored.selected, app.AppThemeMode.island);
    expect(restored.console, app.AppThemeMode.consoleLight);
    expect(app.ThemeStore.preference('"island/console-system"').console,
        app.AppThemeMode.consoleSystem);
  });

  testWidgets('Console follows device brightness but explicit day does not', (tester) async {
    final dispatcher = tester.binding.platformDispatcher;
    addTearDown(dispatcher.clearPlatformBrightnessTestValue);
    dispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpWidget(const app.LanAudioApp(
      key: ValueKey('system'),
      initialTheme: app.AppThemeMode.consoleSystem,
    ));
    await tester.pump();
    ThemeData effective() => Theme.of(tester.element(find.byType(app.MainShell)));
    expect(effective().extension<LanTokens>(), same(LanTokens.light));
    dispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pump();
    expect(effective().extension<LanTokens>(), same(LanTokens.console));
    await tester.pumpWidget(const app.LanAudioApp(
      key: ValueKey('manual-light'),
      initialTheme: app.AppThemeMode.consoleLight,
    ));
    await tester.pump();
    expect(effective().extension<LanTokens>(), same(LanTokens.light));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('switching to Island and restarting preserves Console day', (tester) async {
    const channel = MethodChannel('lan_audio/platform');
    final messenger = tester.binding.defaultBinaryMessenger;
    var persisted = '"console"';
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getThemeMode') return persisted;
      if (call.method == 'setThemeMode') {
        persisted = (call.arguments as Map<Object?, Object?>)['json']! as String;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await app.main();
    await tester.pump();
    app.MainShell shell() => tester.widget(find.byType(app.MainShell));
    shell().onThemeModeChanged(app.AppThemeMode.consoleLight);
    await tester.pump();
    shell().onThemeModeChanged(app.AppThemeMode.island);
    await tester.pump();
    expect(persisted, '"island/console-light"');
    await tester.pumpWidget(const SizedBox.shrink());
    await app.main();
    await tester.pump();
    expect(shell().themeMode, app.AppThemeMode.island);
    expect(shell().consoleThemeMode, app.AppThemeMode.consoleLight);
    shell().onThemeModeChanged(shell().consoleThemeMode);
    await tester.pump();
    final theme = Theme.of(tester.element(find.byType(app.MainShell)));
    expect(theme.extension<LanTokens>(), same(LanTokens.light));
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
