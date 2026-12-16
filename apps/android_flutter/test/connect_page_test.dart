import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_audio_android/ui/pages/connect_page.dart';
import 'package:lan_audio_android/ui/pages/more_page.dart';

const _server = MoreServerData(
  serverId: 'fixture',
  serverName: 'Living Room',
  host: '192.0.2.20',
  wsPort: 40891,
  udpPort: 40892,
  latencyMs: null,
  discoverySource: 'mdns',
);

Future<void> _show(
  WidgetTester tester, {
  List<MoreServerData> servers = const [],
  int mode = 0,
  bool lookupRunning = false,
  bool timedOut = false,
  bool probing = false,
  bool connecting = false,
  bool isZh = false,
  double textScale = 1,
  VoidCallback? onConnect,
  VoidCallback? onScan,
  ValueChanged<int>? onMode,
}) async {
  final controller = TextEditingController();
  addTearDown(controller.dispose);
  String? selected;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: true,
          ),
          child: StatefulBuilder(
            builder: (context, setState) => ConnectPage(
              isZh: isZh,
              connectMode: mode,
              onConnectModeChanged: onMode ?? (_) {},
              isConnecting: connecting,
              probeRunning: probing,
              nsdDiscoveryRunning: lookupRunning,
              discoveryTimedOut: timedOut,
              manualHostController: controller,
              servers: servers,
              selectedServerId: selected,
              onServerSelected: (id) => setState(() => selected = id),
              isRecentHost: (_) => false,
              onConnectSelected: onConnect ?? () {},
              onConnectManual: () {},
              onConnectUsb: () {},
              onScanLan: onScan ?? () {},
              wsConnected: false,
              connectHistory: const [],
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('mDNS stays mDNS without RTT and the selection can connect', (
    tester,
  ) async {
    var requests = 0;
    await _show(tester, servers: const [_server], onConnect: () => requests++);
    final action = find.byKey(const Key('lan_connect_selected'));
    expect(find.text('192.0.2.20:40891 · mDNS'), findsOneWidget);
    expect(tester.widget<FilledButton>(action).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('lan_server_fixture')));
    await tester.pump();
    await tester.ensureVisible(action);
    await tester.tap(action);
    expect(requests, 1);
  });

  testWidgets('a timed-out discovery offers manual and USB fallback', (
    tester,
  ) async {
    int? mode;
    var refreshes = 0;
    await _show(
      tester,
      lookupRunning: true,
      timedOut: true,
      onMode: (next) => mode = next,
      onScan: () => refreshes++,
    );
    expect(find.text('No LAN servers found'), findsOneWidget);
    expect(find.text('Looking for LAN servers'), findsNothing);
    await tester.tap(find.byKey(const Key('lan_scan_button')));
    expect(refreshes, 1);
    await tester.tap(find.byKey(const Key('lan_manual_fallback')));
    expect(mode, 1);
    await tester.tap(find.byKey(const Key('lan_usb_fallback')));
    expect(mode, 2);
  });

  testWidgets('active probe does not queue a second scan', (tester) async {
    await _show(tester, lookupRunning: true, probing: true);
    expect(find.text('Looking for LAN servers'), findsOneWidget);
    final scan = tester.widget<OutlinedButton>(
      find.byKey(const Key('lan_scan_button')),
    );
    expect(scan.onPressed, isNull);
  });

  for (final isZh in [false, true]) {
    testWidgets('LAN discovery stays scrollable at 2x text ($isZh)', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 490);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _show(tester, timedOut: true, isZh: isZh, textScale: 2);
      await tester.ensureVisible(find.byKey(const Key('lan_manual_fallback')));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  }
  for (final mode in [1, 2]) {
    testWidgets('fallback mode $mode fits a short 2x viewport', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 280);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _show(tester, timedOut: true, mode: mode, textScale: 2);
      final action = find.byKey(
        Key(mode == 1 ? 'lan_manual_host' : 'lan_usb_connect'),
      );
      await tester.ensureVisible(action);
      await tester.pump();
      expect(action.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
