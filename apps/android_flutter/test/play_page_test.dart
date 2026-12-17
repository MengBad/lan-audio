import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_audio_android/ui/audio_console_status.dart';
import 'package:lan_audio_android/ui/audio_console_theme.dart';
import 'package:lan_audio_android/ui/pages/play_page.dart';
import 'package:lan_audio_android/ui/widgets/latency_chart_widget.dart';
import 'package:lan_audio_android/ui/widgets/mode_selector_widget.dart';

Future<void> _pumpPlayPage(
  WidgetTester tester, {
  required ConsoleUiState state,
  bool isZh = false,
  bool isConnecting = false,
  bool wsConnected = false,
  bool playbackStopped = true,
  bool reduceMotion = false,
  double scale = 1,
  double? jitter = 6.5,
  VoidCallback? onConnect,
  VoidCallback? onDisconnect,
  VoidCallback? onStop,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAudioConsoleTheme(),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: reduceMotion,
          ),
          child: Scaffold(
            body: PlayPage(
              isZh: isZh,
              consoleState: state,
              statusChipLabel: 'Connection status',
              statusText: 'Current session detail',
              isConnecting: isConnecting,
              wsConnected: wsConnected,
              playbackStopped: playbackStopped,
              metricBufferText: '60',
              metricUnderrunText: '0',
              tcpRoundTripMs: 4,
              modeItems: const [
                ModeSelectorItem(
                  id: 'balanced',
                  name: 'Balanced',
                  desc: 'Daily listening',
                ),
              ],
              currentModeId: 'balanced',
              modeSelectorEnabled: wsConnected,
              onModeSelected: (_) {},
              onStopPlayback: onStop ?? () {},
              onRetryConnection: () {},
              onConnectPressed: onConnect ?? () {},
              onDisconnectPressed: onDisconnect ?? () {},
              serverName: 'Workstation with a deliberately long display name',
              currentLatencyMs: () => 64,
              jitterMs: () => jitter,
              baselineLatencyMs: () => 185,
              effectiveCodec: 'opus',
              sampleRate: 48000,
              channels: 2,
              networkQuality: 2,
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  final title = find.byKey(const Key('play_status_title'));
  final primary = find.byKey(const Key('primary_action'));
  final stop = find.byKey(const Key('danger_action'));

  testWidgets('pending attempt disables another connection request', (
    tester,
  ) async {
    var requests = 0;
    await _pumpPlayPage(
      tester,
      state: ConsoleUiState.idle,
      isConnecting: true,
      onConnect: () => requests++,
    );

    expect(tester.widget<Text>(title).data, 'Connecting');
    expect(tester.widget<ElevatedButton>(primary).onPressed, isNull);
    expect(find.text('Connecting…'), findsOneWidget);
    expect(stop, findsNothing);
    await tester.ensureVisible(primary);
    await tester.tap(primary, warnIfMissed: false);
    expect(requests, 0);
  });

  testWidgets('a live transport can be disconnected even while negotiating', (
    tester,
  ) async {
    var disconnects = 0;
    await _pumpPlayPage(
      tester,
      state: ConsoleUiState.connecting,
      isConnecting: true,
      wsConnected: true,
      onDisconnect: () => disconnects++,
    );

    expect(tester.widget<Text>(title).data, 'Connecting');
    expect(find.text('Disconnect'), findsOneWidget);
    await tester.ensureVisible(primary);
    await tester.tap(primary, warnIfMissed: false);
    expect(disconnects, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('local residual playback keeps its own stop control', (
    tester,
  ) async {
    var stops = 0;
    await _pumpPlayPage(
      tester,
      state: ConsoleUiState.error,
      playbackStopped: false,
      onStop: () => stops++,
    );

    expect(tester.widget<Text>(title).data, 'Connection Problem');
    expect(find.byKey(const Key('retry_action')), findsOneWidget);
    await tester.ensureVisible(stop);
    await tester.tap(stop);
    expect(stops, 1);
  });

  for (final isZh in [false, true]) {
    testWidgets('small screen scrolls at 2x text (isZh: $isZh)', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 460));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _pumpPlayPage(
        tester,
        state: ConsoleUiState.buffering,
        isZh: isZh,
        wsConnected: true,
        playbackStopped: false,
        reduceMotion: true,
        scale: 2,
      );

      expect(tester.widget<Text>(title).data, isZh ? '正在缓冲' : 'Buffering');
      final orb = tester.widget<AnimatedContainer>(
        find.byKey(const Key('play_status_orb')),
      );
      expect(orb.duration, Duration.zero);
      final chart = find.byType(LatencyChartWidget);
      await tester.ensureVisible(chart);
      await tester.pump(const Duration(milliseconds: 500));
      expect(chart.hitTestable(), findsOneWidget);
      expect(find.text('6.5 ms'), findsOneWidget);
      expect(stop, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('no measured jitter must not draw estimated delay', (
    tester,
  ) async {
    await _pumpPlayPage(
      tester,
      state: ConsoleUiState.streaming,
      wsConnected: true,
      jitter: null,
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('No measured samples'), findsOneWidget);
    expect(find.text('64 ms'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
