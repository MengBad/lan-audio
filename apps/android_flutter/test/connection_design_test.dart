import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_audio_android/ui/audio_console_status.dart';
import 'package:lan_audio_android/ui/pages/connect_page.dart';
import 'package:lan_audio_android/ui/pages/more_page.dart';
import 'package:lan_audio_android/ui/pages/play_page.dart';
import 'package:lan_audio_android/ui/tokens/lan_themes.dart';
import 'package:lan_audio_android/ui/widgets/mode_selector_widget.dart';

const _example = MoreServerData(
  serverId: 'demo',
  serverName: 'Demo workstation',
  host: '192.0.2.10',
  wsPort: 39991,
  udpPort: 39992,
  latencyMs: null,
  discoverySource: 'mdns',
);

Widget _connect({
  required TextEditingController host,
  required String? selection,
  required int mode,
  required ValueChanged<int> chooseMode,
  required ValueChanged<String> select,
  required VoidCallback connect,
  VoidCallback? manual,
  bool isZh = false,
}) => ConnectPage(
  isZh: isZh,
  connectMode: mode,
  onConnectModeChanged: chooseMode,
  isConnecting: false,
  probeRunning: false,
  nsdDiscoveryRunning: false,
  discoveryTimedOut: false,
  manualHostController: host,
  servers: const [_example],
  selectedServerId: selection,
  onServerSelected: select,
  isRecentHost: (_) => false,
  onConnectSelected: connect,
  onConnectManual: manual ?? () {},
  onConnectUsb: () {},
  onScanLan: () {},
  wsConnected: false,
  connectHistory: const [],
);

Future<bool> _loadEvidenceFonts() async {
  Future<void> load(String family, Future<ByteData> data) async {
    final loader = FontLoader(family)..addFont(data);
    await loader.load();
  }

  await load('DM Sans', rootBundle.load('assets/fonts/dm_sans/DMSans-Variable.ttf'));
  await load('IBM Plex Mono', rootBundle.load('assets/fonts/ibm_plex_mono/IBMPlexMono-Regular.ttf'));
  await load('MaterialIcons', rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  final cjk = File(
    Platform.environment['LAN_AUDIO_UI_CJK_FONT'] ??
        '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc',
  );
  if (!await cjk.exists()) return false;
  await load('Design CJK', cjk.readAsBytes().then(ByteData.sublistView));
  return true;
}

void main() {
  for (final variant in LanThemeId.values) {
    testWidgets('connects the selected sender at 2x text in ${variant.name}', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final text = TextEditingController();
      addTearDown(text.dispose);
      var mode = 0;
      String? selection;
      var clicks = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLanTheme(variant),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: StatefulBuilder(
                builder: (context, setState) => _connect(
                  host: text,
                  selection: selection,
                  mode: mode,
                  chooseMode: (n) => setState(() => mode = n),
                  select: (id) => setState(() => selection = id),
                  connect: () => clicks++,
                  manual: () => clicks++,
                ),
              ),
            ),
          ),
        ),
      );
      final primary = find.byKey(const Key('lan_connect_selected'));
      final sender = find.byKey(const Key('lan_server_demo'));
      expect(tester.widget<FilledButton>(primary).onPressed, isNull);
      await tester.ensureVisible(sender);
      await tester.tap(sender);
      await tester.pump();
      await tester.ensureVisible(primary);
      await tester.tap(primary);
      expect(clicks, 1);
      // Check the source on the selected live result, not a separate badge
      // or a potentially unrelated mDNS label elsewhere on the page.
      expect(
        find.descendant(
          of: sender,
          matching: find.text('${_example.host}:${_example.wsPort} · mDNS'),
        ),
        findsOneWidget,
      );
      final manualMode = find.byKey(const ValueKey('lan_method_1'));
      await tester.ensureVisible(manualMode);
      await tester.tap(manualMode);
      await tester.pump();
      final manualAction = find.byKey(const Key('lan_connect_manual'));
      expect(tester.widget<FilledButton>(manualAction).onPressed, isNull);
      final input = find.byKey(const Key('lan_manual_host'));
      await tester.ensureVisible(input);
      await tester.enterText(input, '192.0.2.10');
      await tester.pump();
      await tester.ensureVisible(manualAction);
      await tester.tap(manualAction);
      expect(clicks, 2);
      expect(tester.takeException(), isNull);
    });
  }

  final output = Platform.environment['LAN_AUDIO_UI_SCREENSHOT_DIR'];
  if (output == null) return;
  testWidgets('capture actual widgets without live network or timing claims', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final host = TextEditingController();
    addTearDown(host.dispose);
    final hasCjk = await tester.runAsync(_loadEvidenceFonts) ?? false;
    String label(String zh, String en) => hasCjk ? zh : en;

    Future<void> capture(String label, ThemeData theme, Widget view) async {
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: hasCjk
                ? theme.copyWith(textTheme: theme.textTheme.apply(fontFamilyFallback: const ['Design CJK']))
                : theme,
            home: Scaffold(body: view),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final picture = await boundary.toImage(pixelRatio: 2);
        try {
          final data = await picture.toByteData(format: ui.ImageByteFormat.png);
          if (data == null) throw StateError('Unable to export ${label}');
          final folder = Directory(output);
          await folder.create(recursive: true);
          final file = File('${folder.path}/$label.png');
          await file.writeAsBytes(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          );
        } finally {
          picture.dispose();
        }
      });
      expect(tester.takeException(), isNull);
    }

    Widget connect() => _connect(
      host: host,
      selection: _example.serverId,
      mode: 0,
      chooseMode: (_) {},
      select: (_) {},
      connect: () {},
      isZh: hasCjk,
    );
    await capture(
      'android-island-connect-ui',
      buildLanTheme(LanThemeId.island),
      connect(),
    );
    await capture(
      'android-console-light-connect-ui',
      buildLanTheme(LanThemeId.console, consoleBrightness: Brightness.light),
      connect(),
    );
    await capture(
      'android-console-dark-play-ui',
      buildLanTheme(LanThemeId.console),
      PlayPage(
        isZh: hasCjk,
        consoleState: ConsoleUiState.streaming,
        statusChipLabel: label('播放状态演示', 'Playback preview'),
        statusText: label('测试画面，不含网络或音频实测数据。', 'Test view. No measured network or audio data.'),
        isConnecting: false,
        wsConnected: true,
        playbackStopped: false,
        metricBufferText: '—',
        metricUnderrunText: '—',
        tcpRoundTripMs: null,
        modeItems: [
          ModeSelectorItem(id: 'ultra_low_latency', name: label('极速', 'Ultra'), desc: ''),
          ModeSelectorItem(id: 'low_latency', name: label('低延迟', 'Low'), desc: ''),
          ModeSelectorItem(id: 'balanced', name: label('均衡', 'Balanced'), desc: ''),
          ModeSelectorItem(id: 'high_quality', name: label('高质量', 'High quality'), desc: ''),
        ],
        currentModeId: 'balanced',
        modeSelectorEnabled: true,
        onModeSelected: (_) {},
        onStopPlayback: () {},
        onRetryConnection: () {},
        onConnectPressed: () {},
        onDisconnectPressed: () {},
        serverName: 'Demo workstation',
        currentLatencyMs: () => null,
        baselineLatencyMs: () => null,
        jitterMs: () => null,
        effectiveCodec: '',
        sampleRate: 48000,
        channels: 2,
      ),
    );
    await tester.pumpWidget(const SizedBox());
  });
}
